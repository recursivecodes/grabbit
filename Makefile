# Grabbit build and release.
#
#   make              dev build for this Mac (build/Grabbit.app)
#   make run          dev build, then open it (quitting a running Grabbit first)
#   make test         run the tests (app logic + release scripts)
#   make release      sign, notarize and publish the next version (worked out from commits)
#   make release VERSION=0.5.0
#   make version      show the next version and why, without building
#   make release-dry  everything except upload, tag and push
#   make url          print the download page address
#
# One-time setup: make setup (see README → Releasing).

.PHONY: build run test test-app test-scripts universal release release-dry version url infra infra-apply domain domain-apply notary-setup setup clean help

# Dev builds use the release signing identity when release.local.env has one,
# so Screen Recording permission carries over between dev and release builds.
LOCAL_ENV = if [ -f release.local.env ]; then set -a; . ./release.local.env; set +a; fi;

build:
	@$(LOCAL_ENV) bash build.sh

# Quits a running Grabbit first (a normal quit, so it saves), or `open` would
# just bring the old build to the front.
APP_ID = com.agilezulu.grabbit

run: build
	@if pgrep -qx Grabbit; then \
		echo "Quitting the running Grabbit…"; \
		osascript -e 'if application id "$(APP_ID)" is running then tell application id "$(APP_ID)" to quit'; \
		for i in $$(seq 50); do pgrep -qx Grabbit || break; sleep 0.1; done; \
		if pgrep -qx Grabbit; then echo "Grabbit didn't quit; stopping it."; pkill -x Grabbit; sleep 0.5; fi; \
	fi
	open build/Grabbit.app

# Tests: the app's logic (Swift Testing, via Package.swift) and the release
# scripts (Python unittest). `make release` runs these first.
test: test-app test-scripts

test-app:
	swift test

test-scripts:
	python3 -m unittest discover -s Tests/scripts

universal:
	@$(LOCAL_ENV) UNIVERSAL=1 bash build.sh

release:
	VERSION=$(VERSION) scripts/release.sh

release-dry:
	DRY_RUN=1 VERSION=$(VERSION) scripts/release.sh

version:
	@scripts/next_version.sh

# Prints the download page address (to share with the team).
url:
	@. ./release.local.env 2>/dev/null; \
	if [ -n "$$CF_DOMAIN" ]; then echo "https://$${DOWNLOAD_DOMAIN:-$$CF_DOMAIN}/$$PREFIX/index.html"; \
	else echo "Not set up yet: run make infra-apply."; fi

# Shows what the one-time AWS setup would create; infra-apply creates it.
infra:
	scripts/infra.sh

infra-apply:
	scripts/infra.sh --apply

# Shows / applies serving downloads from DOWNLOAD_DOMAIN (our own hostname).
domain:
	scripts/domain.sh

domain-apply:
	scripts/domain.sh --apply

# Stores notarization credentials in your keychain. notarytool asks for an
# app-specific password (appleid.apple.com → Sign-In and Security).
notary-setup:
	@test -f release.local.env || { echo "Run make setup first."; exit 1; }
	@. ./release.local.env; \
	read -p "Apple ID email: " APPLE_ID; \
	read -p "Team ID (10 characters, developer.apple.com → Membership): " TEAM_ID; \
	xcrun notarytool store-credentials "$${NOTARY_PROFILE:-grabbit-notary}" \
		--apple-id "$$APPLE_ID" --team-id "$$TEAM_ID"

setup:
	@test -f release.local.env || cp release.local.env.example release.local.env
	@echo "1. Edit release.local.env (SIGN_IDENTITY, AWS_PROFILE)."
	@echo "2. make notary-setup"
	@echo "3. aws sso login --profile <profile>; make infra (preview); make infra-apply"

clean:
	rm -rf build dist .build

help:
	@sed -n '1,12p' Makefile
