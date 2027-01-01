# shellcheck shell=bash
# shellcheck disable=SC2034
# Inputs used by the platform builds and their release notes.
mac=(. ':(exclude)docs' ':(exclude)research' ':(exclude).agents' ':(exclude).claude'
     ':(exclude).out-of-scope' ':(exclude)evals' ':(exclude)Tools' ':(exclude)iPhone' ':(exclude)Omarchy'
     ':(exclude).github/workflows/omarchy.yml' ':(exclude)scripts/omarchy_release.py' ':(exclude)scripts/test-omarchy-release.py'
     ':(exclude,glob)**/*.md'
     ':(exclude)LICENSE'
     # Review, checks and development harnesses. Keep shared setup, signing,
     # beta/stable workflows and unknown paths eligible for a release.
     ':(exclude).github/workflows/checks.yml' ':(exclude).github/workflows/warm.yml'
     ':(exclude).github/workflows/auto-merge.yml' ':(exclude).github/workflows/pr-ready.yml'
     ':(exclude).github/workflows/readme.yml' ':(exclude).github/workflows/greptile.yml'
     ':(exclude)greptile.json' ':(exclude).github/actions/check-stage'
     ':(exclude)scripts/check.sh' ':(exclude)scripts/checks-scope.sh' ':(exclude)scripts/test-checks-scope.sh'
     ':(exclude)scripts/ci-mtimes.py' ':(exclude)scripts/ci-rebuild.sh' ':(exclude)scripts/ci-trim-packages.sh'
     ':(exclude)scripts/test-ci-trim-packages.sh' ':(exclude)scripts/test-guardrails.sh'
     ':(exclude)scripts/check_readme.py' ':(exclude)scripts/test_check_readme.py'
     ':(exclude)scripts/live-test' ':(exclude)scripts/relaunch.sh'
     ':(exclude)scripts/app-lock.sh'
     # Deciding what ships, and describing it, changes neither app.
     ':(exclude)scripts/release-paths.sh' ':(exclude)scripts/beta-ship.sh' ':(exclude)scripts/test-beta-ship.sh'
     ':(exclude)scripts/release-notes.sh')

omarchy=(Omarchy Core Cleaner Command VERSION scripts/blood.sh scripts/llama.sh scripts/build-cleaner.sh scripts/build-command.sh
         .github/workflows/omarchy.yml
         'Packages/MorseKit/Sources/MorseDictation/Resources/starter-*.txt'
         ':(exclude,glob)**/*.md' ':(exclude)Omarchy/tests')
