#!/usr/bin/env bats

# Tests for bin/run-claude-code image pull functionality

load test_helper

ORIGINAL_SCRIPT="$BATS_TEST_DIRNAME/../bin/run-claude-code"

setup() {
    create_test_workspace

    # Fixed path for tracking docker calls (avoids $$ PID mismatch in subprocesses)
    export DOCKER_CALL_LOG="/tmp/test-docker-calls-$$"

    # Create a temporary bin directory for mock commands
    export MOCK_BIN="/tmp/test-mock-bin-$$"
    mkdir -p "$MOCK_BIN"

    # Create mock docker command that succeeds by default
    # Uses DOCKER_CALL_LOG env var (inherited) instead of $$ (which would be the mock's PID)
    cat > "$MOCK_BIN/docker" << 'MOCK'
#!/bin/bash
echo "$@" >> "$DOCKER_CALL_LOG"
exit 0
MOCK
    chmod +x "$MOCK_BIN/docker"

    # Create a modified script that uses our mock docker and skips actual container run
    export TEST_SCRIPT="/tmp/test-run-claude-code-$$.sh"
    sed -e "s|eval \"\$cmd\"|echo \"Would run container\"|g" \
        "$ORIGINAL_SCRIPT" > "$TEST_SCRIPT"
    chmod +x "$TEST_SCRIPT"

    # Clean up docker call log
    rm -f "$DOCKER_CALL_LOG"

    # Ensure mock docker is found first
    export PATH="$MOCK_BIN:$PATH"
}

teardown() {
    cleanup_test_workspace
    rm -rf "$MOCK_BIN"
    rm -f "$TEST_SCRIPT"
    rm -f "$DOCKER_CALL_LOG"
}

@test "run-claude-code: pulls image by default" {
    run "$TEST_SCRIPT"

    assert_success
    assert_output_contains "Checking for updates"
    assert_output_contains "Image up to date"
    # Verify docker pull was called
    assert_file_exists "$DOCKER_CALL_LOG"
    assert_file_contains "$DOCKER_CALL_LOG" "pull wraithrmm/claude-code-docker:latest"
}

@test "run-claude-code: --no-pull skips image pull" {
    run "$TEST_SCRIPT" --no-pull

    assert_success
    assert_output_contains "Skipping image pull (--no-pull)"
    refute_output_contains "Checking for updates"
    # Verify docker pull was NOT called (only docker info should be in log)
    if [[ -f "$DOCKER_CALL_LOG" ]]; then
        refute_file_contains "$DOCKER_CALL_LOG" "pull"
    fi
}

@test "run-claude-code: shows --no-pull hint during pull" {
    run "$TEST_SCRIPT"

    assert_success
    assert_output_contains "Use --no-pull to skip this step"
}

@test "run-claude-code: graceful fallback when pull fails" {
    # Replace mock docker with one that fails on pull
    cat > "$MOCK_BIN/docker" << 'MOCK'
#!/bin/bash
echo "$@" >> "$DOCKER_CALL_LOG"
if [[ "$1" == "pull" ]]; then
    exit 1
fi
exit 0
MOCK
    chmod +x "$MOCK_BIN/docker"

    run "$TEST_SCRIPT"

    assert_success
    assert_output_contains "Warning: Failed to pull latest image. Using cached version if available."
}

@test "run-claude-code: --dry-run shows pull would occur" {
    run "$TEST_SCRIPT" --dry-run

    assert_success
    assert_output_contains "Would execute: docker pull"
}

@test "run-claude-code: --dry-run with --no-pull shows pull would be skipped" {
    run "$TEST_SCRIPT" --dry-run --no-pull

    assert_success
    assert_output_contains "Would skip: docker pull"
}

@test "run-claude-code: --help includes --no-pull" {
    run "$TEST_SCRIPT" --help

    assert_success
    assert_output_contains "--no-pull"
    assert_output_contains "Skip pulling the latest image"
}

@test "run-claude-code: --run starts the command detached, restarted unless stopped" {
    run "$TEST_SCRIPT" --no-pull --dry-run --run "my-loop --every 5m"

    assert_success
    assert_output_contains "docker run -d --restart unless-stopped --name claude-code-run-"
    assert_output_contains '/bin/bash -c my-loop\ --every\ 5m'
    refute_output_contains "-it --rm"
}

@test "run-claude-code: --run publishes no OAuth port unless --oauth-port is given" {
    run "$TEST_SCRIPT" --no-pull --dry-run --run "my-loop"
    assert_success
    refute_output_contains ":3334"

    run "$TEST_SCRIPT" --no-pull --dry-run --run "my-loop" --oauth-port 4444
    assert_success
    assert_output_contains "-p 4444:3334"
}

@test "run-claude-code: --name names the container, and a bad name is refused" {
    run "$TEST_SCRIPT" --no-pull --dry-run --run "my-loop" --name agent-loop
    assert_success
    assert_output_contains "--name agent-loop "

    run "$TEST_SCRIPT" --no-pull --dry-run --name "bad name"
    assert_failure
    assert_output_contains "--name requires a container name"
}

@test "run-claude-code: without --run the container stays interactive with the OAuth port" {
    run "$TEST_SCRIPT" --no-pull --dry-run

    assert_success
    assert_output_contains "docker run -it --rm -p 3334:3334"
    assert_output_contains "wraithrmm/claude-code-docker:latest /bin/bash"
}

@test "run-claude-code: --claude-dir and --claude-json replace the config mounts" {
    run "$TEST_SCRIPT" --no-pull --dry-run --claude-dir "$BATS_TEST_TMPDIR/team one/claude" --claude-json "$BATS_TEST_TMPDIR/team/c.json"
    assert_success
    assert_output_contains "-v $BATS_TEST_TMPDIR/team/c.json:/root/.claude.json"
    assert_output_contains "-v $BATS_TEST_TMPDIR/team\\ one/claude:/root/.claude "
    [ -d "$BATS_TEST_TMPDIR/team one/claude" ]
    [ "$(cat "$BATS_TEST_TMPDIR/team/c.json")" = "{}" ]
    refute_output_contains "$HOME/.claude"
}

@test "run-claude-code: --claude-dir and --claude-json must be absolute" {
    run "$TEST_SCRIPT" --no-pull --dry-run --claude-dir relative/dir
    assert_failure
    assert_output_contains "--claude-dir requires an absolute path"

    run "$TEST_SCRIPT" --no-pull --dry-run --claude-json c.json
    assert_failure
    assert_output_contains "--claude-json requires an absolute path"
}

@test "run-claude-code: --volume adds repeatable mounts, with :ro kept" {
    run "$TEST_SCRIPT" --no-pull --dry-run --volume /tmp/a:/workspace/a --volume "/tmp/b c:/workspace/b:ro"
    assert_success
    assert_output_contains '-v /tmp/a:/workspace/a'
    assert_output_contains '-v /tmp/b\ c:/workspace/b:ro'
    assert_output_contains "-v /var/run/docker.sock:/var/run/docker.sock"
}

@test "run-claude-code: a malformed --volume is refused" {
    run "$TEST_SCRIPT" --no-pull --dry-run --volume relative:/x
    assert_failure
    assert_output_contains "--volume requires SRC:DST"

    run "$TEST_SCRIPT" --no-pull --dry-run --volume /tmp/a
    assert_failure
}

@test "run-claude-code: --env adds repeatable variables and a bad name is refused" {
    run "$TEST_SCRIPT" --no-pull --dry-run --env A_B=1 --env "C=two words"
    assert_success
    assert_output_contains '-e A_B=1'
    assert_output_contains '-e C=two\ words'
    assert_output_contains '-e RUN_AS_ROOT=true'

    run "$TEST_SCRIPT" --no-pull --dry-run --env "1bad=x"
    assert_failure
    assert_output_contains "--env requires NAME=VALUE"
}

@test "run-claude-code: the default mounts and flags are unchanged without the new options" {
    run "$TEST_SCRIPT" --no-pull --dry-run
    assert_success
    assert_output_contains "-v $HOME/.claude.json:/root/.claude.json"
    assert_output_contains "-v $HOME/.claude:/root/.claude "
}
