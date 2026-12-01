"""Tests for the release scripts: the version bump (scripts/next_version.sh)
and the release notes, feed and download page (scripts/release_page.py).

Run with `make test`, or: python3 -m unittest discover -s Tests/scripts
"""
import json
import pathlib
import shutil
import subprocess
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
SCRIPTS = ROOT / "scripts"


def run(*cmd, cwd, check=True):
    return subprocess.run(cmd, cwd=cwd, check=check, capture_output=True, text=True)


class NextVersionTests(unittest.TestCase):
    """next_version.sh in a throwaway repo, so real tags and history don't matter."""

    def setUp(self):
        self.repo = pathlib.Path(tempfile.mkdtemp(prefix="grabbit-version-"))
        self.addCleanup(shutil.rmtree, self.repo)
        (self.repo / "scripts").mkdir()
        shutil.copy(SCRIPTS / "next_version.sh", self.repo / "scripts")
        self.git("init", "-q", "-b", "mine")
        self.git("config", "user.email", "test@example.com")
        self.git("config", "user.name", "Test")
        self.git("config", "commit.gpgsign", "false")
        self.git("config", "tag.gpgsign", "false")

    def git(self, *args):
        return run("git", *args, cwd=self.repo)

    def commit(self, subject, body=""):
        message = subject + ("\n\n" + body if body else "")
        self.git("commit", "-q", "--allow-empty", "-m", message)

    def tag(self, name):
        self.git("tag", "-a", name, "-m", name)

    def next_version(self):
        result = run("bash", "scripts/next_version.sh", cwd=self.repo, check=False)
        return result.returncode, result.stdout.splitlines()

    def released(self, version, *subjects):
        self.commit("chore: start")
        self.tag(f"v{version}")
        for s in subjects:
            self.commit(s)
        code, lines = self.next_version()
        self.assertEqual(code, 0, lines)
        return lines[0]

    def test_fixes_bump_the_patch(self):
        self.assertEqual(self.released("0.4.3", "fix: a", "tweak: b"), "0.4.4")

    def test_internal_changes_bump_the_patch(self):
        self.assertEqual(self.released("0.4.3", "build: a", "docs: b"), "0.4.4")

    def test_a_feature_bumps_the_minor(self):
        self.assertEqual(self.released("0.4.3", "fix: a", "feat: b"), "0.5.0")

    def test_a_scoped_feature_bumps_the_minor(self):
        self.assertEqual(self.released("0.4.3", "feat(editor): b"), "0.5.0")

    def test_a_breaking_change_bumps_the_major(self):
        self.assertEqual(self.released("0.4.3", "feat!: b"), "1.0.0")
        self.assertEqual(self.released("1.0.0", "fix(io)!: c"), "2.0.0")

    def test_breaking_change_in_a_body_bumps_the_major(self):
        self.commit("chore: start")
        self.tag("v0.4.3")
        self.commit("fix: a", body="BREAKING CHANGE: the sidecar format changed")
        self.assertEqual(self.next_version()[1][0], "1.0.0")

    def test_the_reason_counts_the_changes(self):
        self.released("0.4.3", "feat: a", "fix: b", "fix: c", "chore: d")
        _, lines = self.next_version()
        self.assertEqual(lines[1], "minor: 1 new feature, 2 fixes, 1 other change since v0.4.3")

    def test_nothing_new_means_no_release(self):
        self.commit("chore: start")
        self.tag("v0.4.3")
        code, _ = self.next_version()
        self.assertEqual(code, 1)

    def test_the_first_release_starts_from_zero(self):
        self.commit("feat: first")
        self.assertEqual(self.next_version()[1][0], "0.1.0")

    def test_tags_off_this_branch_are_ignored(self):
        # A tag fetched from upstream mustn't hijack the numbering.
        self.commit("chore: start")
        self.tag("v0.4.3")
        self.git("checkout", "-q", "-b", "other")
        self.commit("chore: elsewhere")
        self.tag("v9.0.0")
        self.git("checkout", "-q", "mine")
        self.commit("fix: here")
        self.assertEqual(self.next_version()[1][0], "0.4.4")


class ReleasePageTests(unittest.TestCase):
    """release_page.py: what the team sees on the download page and in the feed."""

    BASE = "https://downloads.example.com/abc123"

    def setUp(self):
        self.out = pathlib.Path(tempfile.mkdtemp(prefix="grabbit-page-"))
        self.addCleanup(shutil.rmtree, self.out)

    def publish(self, version, subjects, history=None):
        notes = self.out / "notes.txt"
        notes.write_text("\n".join(subjects) + "\n")
        releases = self.out / "releases.json"
        releases.write_text(json.dumps(history if history is not None else []))
        run("python3", "-I", str(SCRIPTS / "release_page.py"),
            "--version", version, "--zip", f"Grabbit-{version}.zip", "--sha", "f" * 64,
            "--size", "1310239", "--notes", str(notes), "--releases", str(releases),
            "--base", self.BASE, "--out", str(self.out), cwd=ROOT)
        return (json.loads((self.out / "releases.json").read_text()),
                json.loads((self.out / "latest.json").read_text()),
                (self.out / "index.html").read_text())

    def test_notes_are_grouped_for_the_team(self):
        releases, _, _ = self.publish("0.5.0", [
            "feat: images now save automatically",
            "fix: pasting keeps its shape",
            "tweak: smoother zoom",
            "perf: faster export",
            "feat(editor): balloons",
            "chore: tidy", "build: release script", "ci: workflow", "docs: readme",
            "test: more tests", "refactor: split file", "style: format",
            "Merge-free subject without a type",
        ])
        self.assertEqual(releases[0]["notes"], {
            "New": ["Images now save automatically", "Balloons"],
            "Improvements": ["Smoother zoom", "Faster export", "Merge-free subject without a type"],
            "Fixes": ["Pasting keeps its shape"],
        })

    def test_only_internal_changes_make_a_maintenance_release(self):
        releases, _, page = self.publish("0.4.1", ["chore: a", "build: b"])
        self.assertEqual(releases[0]["notes"], {})
        self.assertIn("Maintenance release.", page)

    def test_the_feed_points_at_the_new_download(self):
        _, latest, _ = self.publish("0.5.0", ["fix: a"])
        self.assertEqual(latest["version"], "0.5.0")
        self.assertEqual(latest["url"], f"{self.BASE}/Grabbit-0.5.0.zip")
        self.assertEqual(latest["page"], f"{self.BASE}/index.html")
        self.assertEqual(latest["sha256"], "f" * 64)

    def test_history_keeps_older_releases_newest_first(self):
        old = {"version": "0.4.0", "date": "2026-11-01", "zip": "Grabbit-0.4.0.zip",
               "url": f"{self.BASE}/Grabbit-0.4.0.zip", "sha256": "0" * 64, "size": 1, "notes": ["Old note"]}
        releases, _, page = self.publish("0.5.0", ["fix: a"], history=[old])
        self.assertEqual([r["version"] for r in releases], ["0.5.0", "0.4.0"])
        self.assertIn("Earlier versions", page)
        self.assertIn("Old note", page)   # notes from before grouping still show

    def test_republishing_a_version_replaces_it(self):
        releases, _, _ = self.publish("0.5.0", ["fix: a"])
        releases, _, _ = self.publish("0.5.0", ["fix: b"], history=releases)
        self.assertEqual([r["version"] for r in releases], ["0.5.0"])
        self.assertEqual(releases[0]["notes"], {"Fixes": ["B"]})

    def test_the_page_offers_the_download(self):
        _, _, page = self.publish("0.5.0", ["fix: a"])
        self.assertIn(f'href="{self.BASE}/Grabbit-0.5.0.zip"', page)
        self.assertIn("Download Grabbit 0.5.0", page)
        self.assertIn("1.3 MB", page)

    def test_notes_are_escaped(self):
        _, _, page = self.publish("0.5.0", ["fix: <script>alert(1)</script> & more"])
        self.assertNotIn("<script>", page)
        self.assertIn("&lt;script&gt;", page)


if __name__ == "__main__":
    unittest.main()
