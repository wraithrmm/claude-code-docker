# Claude Code Launcher

A wrapper script to run Claude Code in Docker with automatic dependency management.

## Quick Start

```bash
# From the repository root
./bin/run-claude-code
```

That's it! The script will:
1. Check if Docker is installed (with installation tips if not)
2. Create any missing dependencies automatically
3. Pull the latest Docker image (skip with `--no-pull`)
4. Launch the Claude Code container

## Options

| Flag | Description |
|------|-------------|
| `--host-network` | Use host networking instead of bridge (default) |
| `--no-docker-sock` | Don't mount Docker socket into container |
| `--no-pull` | Skip pulling the latest image before running |
| `--oauth-port PORT` | Host port for MCP OAuth callbacks (default: 3334) |
| `--claude-dir DIR` | Mount DIR as `/root/.claude` instead of `~/.claude` (absolute path, created if missing) |
| `--claude-json FILE` | Mount FILE as `/root/.claude.json` instead of `~/.claude.json` (absolute path, created as `{}` if missing) |
| `--volume SRC:DST[:ro]` | Add a bind mount with absolute paths; repeatable |
| `--env NAME=VALUE` | Set an environment variable in the container; repeatable |
| `--run "COMMAND"` | Run COMMAND in the background instead of an interactive shell (see below) |
| `--name NAME` | Container name (with `--run`, default: `claude-code-run-<current folder name>`) |
| `--dry-run` | Print the docker command without executing |
| `--help` | Show help message |

## Running a command in the background

`--run` starts the container once and leaves it running COMMAND, so slow container start-up is
paid only once. The container is detached (`docker run -d`) and Docker restarts it if COMMAND
exits or Docker itself restarts, until you stop it. It gets the same mounts and environment as an
interactive container, and publishes no OAuth port unless you pass `--oauth-port`, so it never
holds the port an interactive container needs.

```bash
cd /path/to/your/project
./bin/run-claude-code --run "my-loop --every 5m"   # container claude-code-run-<folder>
docker logs -f claude-code-run-myproject           # follow its output
docker stop claude-code-run-myproject && docker rm claude-code-run-myproject
```

A second `--run` from the same folder fails on the container name rather than starting a
duplicate. Use `--name` to run several from one folder.

## Separate config folder, extra mounts and variables

`--claude-dir` and `--claude-json` swap the host paths mounted at `/root/.claude` and
`/root/.claude.json`, so one machine can run several isolated Claude setups. `--volume` and
`--env` add mounts and variables. Every path is shell-quoted in the generated command.

```bash
./bin/run-claude-code --run "my-loop" --name team-loop \
  --claude-dir ~/.agent-teams/teams/ce/claude --claude-json ~/.agent-teams/teams/ce/claude.json \
  --volume "$HOME/.agent-teams/machine:/workspace/machine" --env AGENT_TEAMS_MACHINE_DIR=/workspace/machine
```

The PowerShell launcher (`run-claude-code.ps1`) does not have these flags: they exist for
agent-teams, which runs only on macOS.

## Examples

```bash
# Default (bridge networking)
./bin/run-claude-code

# With host networking (needed for some local services)
./bin/run-claude-code --host-network

# See what command would run without executing
./bin/run-claude-code --dry-run

# Skip image update check (use cached image)
./bin/run-claude-code --no-pull

# Without Docker-in-Docker capability
./bin/run-claude-code --no-docker-sock
```

## Dependencies

The script automatically creates these if they don't exist:

| Path | Purpose |
|------|---------|
| `~/.claude.json` | Claude authentication/configuration |
| `~/.claude/` | Claude persistent state |
| `/Users/claude-code/` (macOS) | Shared workspace directory |
| `/home/claude-code/` (Linux) | Shared workspace directory |

## What Gets Mounted

| Host Path | Container Path | Purpose |
|-----------|----------------|---------|
| Current directory | `/workspace/project` | Your codebase |
| `~/.claude.json` | `/root/.claude.json` | Auth config |
| `~/.claude/` | `/root/.claude/` | Persistent state |
| `/var/run/docker.sock` | `/var/run/docker.sock` | Docker-in-Docker |
| `/Users/claude-code/` or `/home/claude-code/` | Same path | Shared files |

## Environment Variables

The container receives these environment variables:

| Variable | Value |
|----------|-------|
| `HOST_PWD` | Current working directory on host |
| `HOST_USER` | Username on host machine |
| `RUN_AS_ROOT` | `true` |

## Troubleshooting

### Docker not found
The script will show platform-specific installation instructions.

### Permission denied creating workspace directory
On macOS/Linux, the workspace directory (`/Users/claude-code/` or `/home/claude-code/`) may need sudo:
```bash
sudo mkdir -p /Users/claude-code  # macOS
sudo chown $(whoami) /Users/claude-code

# or on Linux
sudo mkdir -p /home/claude-code
sudo chown $(whoami) /home/claude-code
```

### Docker daemon not running
- **macOS**: Start Docker Desktop
- **Linux**: `sudo systemctl start docker`
- **Windows**: Start Docker Desktop

---

## Windows (PowerShell)

A PowerShell equivalent of the bash launcher is provided for Windows users.

### Quick Start

```powershell
# From the repository root
.\bin\run-claude-code.ps1
```

If you get an execution policy error, use one of these approaches:

```powershell
# Option 1: Bypass for a single run (no admin required)
powershell -ExecutionPolicy Bypass -File .\bin\run-claude-code.ps1

# Option 2: Set policy permanently for your user (requires admin)
Set-ExecutionPolicy RemoteSigned -Scope CurrentUser
```

### Prerequisites

- **Docker Desktop for Windows** — [Download](https://www.docker.com/products/docker-desktop)
- **PowerShell 5.1+** (built into Windows 10/11) or **PowerShell Core 7+**

### Options

The script supports both PowerShell-style (`-PascalCase`) and bash-style (`--kebab-case`) flags:

| PowerShell Flag | Bash-Style Alias | Description |
|-----------------|------------------|-------------|
| `-HostNetwork` | `--host-network` | Use host networking instead of bridge |
| `-NoDockerSock` | `--no-docker-sock` | Don't mount Docker socket into container |
| `-NoPull` | `--no-pull` | Skip pulling the latest image before running |
| `-OAuthPort PORT` | `--oauth-port PORT` | Host port for MCP OAuth callbacks (default: 3334) |
| `-DryRun` | `--dry-run` | Print the docker command without executing |
| `-Help` | `--help` | Show help message |

### Examples

```powershell
# Default (bridge networking)
.\bin\run-claude-code.ps1

# With host networking
.\bin\run-claude-code.ps1 -HostNetwork

# See what command would run without executing
.\bin\run-claude-code.ps1 -DryRun

# Skip image update check
.\bin\run-claude-code.ps1 -NoPull

# Bash-style flags also work
.\bin\run-claude-code.ps1 --dry-run --no-pull
```

### Windows-Specific Paths

| Path | Purpose |
|------|---------|
| `%USERPROFILE%\.claude.json` | Claude authentication/configuration |
| `%USERPROFILE%\.claude\` | Claude persistent state |
| `%USERPROFILE%\claude-code\` | Shared workspace directory |

### Windows Volume Mounts

| Host Path | Container Path | Purpose |
|-----------|----------------|---------|
| Current directory | `/workspace/project` | Your codebase |
| `%USERPROFILE%\.claude.json` | `/root/.claude.json` | Auth config |
| `%USERPROFILE%\.claude\` | `/root/.claude/` | Persistent state |
| `\\.\pipe\docker_engine` | `/var/run/docker.sock` | Docker-in-Docker |
| `%USERPROFILE%\claude-code\` | `/Users/claude-code` | Shared files |

### Windows Troubleshooting

#### Docker not found
Install Docker Desktop from https://www.docker.com/products/docker-desktop

#### Workspace directory permissions
Creating `C:\Users\claude-code\` may require administrator privileges. Run PowerShell as Administrator if the script reports a permission error, or create the directory manually.
