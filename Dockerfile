ARG PHP_VERSION=8.3
ARG OS_RELEASE=-bookworm
# Base image - replace with your PHP/Apache base image
FROM php:${PHP_VERSION}-apache${OS_RELEASE}

ARG TAGGED_VERSION
ARG CACHE_BUST

LABEL "service"="claudecode" \
    "version"="${TAGGED_VERSION}" \
    "org.opencontainers.image.licenses"="PolyForm-Shield-1.0.0" \
    "org.opencontainers.image.title"="Claude Code Docker" \
    "org.opencontainers.image.description"="Containerized Claude Code development environment" \
    "org.opencontainers.image.vendor"="Richard Mann"

# Update and install system packages
RUN apt-get update && \
    apt-get upgrade -y && \
    apt-get install --no-install-recommends -y \
    ca-certificates \
    curl \
    fonts-liberation \
    git \
    gnupg \
    gosu \
    gpg \
    jq \
    libasound2 \
    libatk-bridge2.0-0 \
    libdrm2 \
    libgbm1 \
    libgtk-3-0 \
    libnss3 \
    libxrandr2 \
    libxss1 \
    lsb-release \
    python-is-python3 \
    python3 \
    python3-pip \
    software-properties-common \
    tmux \
    tree \
    unzip \
    wget \
    xdg-utils && \
    apt-get clean && \
    apt-get autoclean && \
    apt-get autoremove -y && \
    rm -rf /var/lib/apt/lists/* && \
    rm -rf /var/cache/apt/archives/* && \
    rm -rf /tmp/* && \
    rm -rf /var/tmp/*

# Install Docker CE (version 24+) and docker-compose to allow claude to run Unit Tests
# Add Docker's official GPG key and repository
RUN curl -fsSL https://download.docker.com/linux/debian/gpg | gpg --dearmor -o /usr/share/keyrings/docker-archive-keyring.gpg \
    && echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/docker-archive-keyring.gpg] https://download.docker.com/linux/debian $(lsb_release -cs) stable" | tee /etc/apt/sources.list.d/docker.list > /dev/null \
    && apt-get update \
    && apt-get install --no-install-recommends -y \
    docker-ce \
    docker-ce-cli \
    containerd.io \
    docker-compose-plugin  && \
    apt-get clean && \
    apt-get autoclean && \
    apt-get autoremove -y && \
    rm -rf /var/lib/apt/lists/* && \
    rm -rf /var/cache/apt/archives/* && \
    rm -rf /tmp/* && \
    rm -rf /var/tmp/* && \
    docker --version && \
    docker compose version

# Install Node.js (required for Claude Code)
# Using NodeSource repository for latest LTS
# Security: remove corepack after install. corepack vendors undici inside corepack.cjs
# (CVE-2026-12151, WebSocket DoS) and is the sole carrier of that finding. It only
# provides yarn/pnpm shims, which this npm-only image never uses, and Node 25+ no
# longer bundles it. npm itself is a separate global module and is unaffected.
RUN curl -fsSL https://deb.nodesource.com/setup_lts.x | bash - \
    && apt-get install --no-install-recommends -y \
    nodejs && \
    apt-get clean && \
    apt-get autoclean && \
    apt-get autoremove -y && \
    rm -rf /var/lib/apt/lists/* && \
    rm -rf /var/cache/apt/archives/* && \
    rm -rf /tmp/* && \
    rm -rf /var/tmp/* && \
    node --version && \
    npm --version && \
    npm uninstall -g corepack || true; \
    rm -rf /usr/lib/node_modules/corepack && \
    rm -f /usr/bin/corepack /usr/local/bin/corepack && \
    ! command -v corepack

# Install Terraform and dependencies
# Detect architecture for binary downloads (amd64 or arm64)
RUN wget -O - https://apt.releases.hashicorp.com/gpg | gpg --dearmor -o /usr/share/keyrings/hashicorp-archive-keyring.gpg && \
    echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/hashicorp-archive-keyring.gpg] https://apt.releases.hashicorp.com $(lsb_release -cs) main" | tee /etc/apt/sources.list.d/hashicorp.list && \
    apt-get update && \
    apt-get install --no-install-recommends -y \
    terraform && \
    apt-get clean && \
    apt-get autoclean && \
    apt-get autoremove -y && \
    rm -rf /var/lib/apt/lists/* && \
    rm -rf /var/cache/apt/archives/* && \
    rm -rf /tmp/* && \
    rm -rf /var/tmp/* && \
    pip3 install --no-cache-dir --break-system-packages \
    pre-commit \
    pytest \
    pytest-cov \
    pytest-mock \
    pytest-asyncio \
    pytest-xdist && \
    ARCH=$(dpkg --print-architecture) && \
    echo "=== Downloading tflint for ${ARCH} ===" && \
    TFLINT_URL=$(curl -s https://api.github.com/repos/terraform-linters/tflint/releases/latest | jq -r ".assets[] | select(.name | test(\"linux_${ARCH}.zip$\")) | .browser_download_url") && \
    echo "tflint URL: ${TFLINT_URL}" && \
    curl -fsSL "${TFLINT_URL}" -o tflint.zip && unzip tflint.zip && rm tflint.zip && mv tflint /usr/bin/ && \
    npm install -g markdownlint-cli

# Install Claude Code and dependencies
RUN npm install -g \
    @anthropic-ai/claude-code \
    bats && \
    curl -LsSf https://astral.sh/uv/install.sh | env UV_INSTALL_DIR="/usr/bin" sh && \
    claude --version

# Security: patch vulnerable transitive dependencies bundled inside npm and global packages
# CVE-2026-26996, CVE-2026-27903, CVE-2026-27904: minimatch <10.2.3 (ReDoS)
# CVE-2026-26960, GHSA-qffp-2rhf-9h96: tar <7.5.10 (Hardlink path traversal)
# CVE-2026-31802: tar <7.5.11 (Drive-relative symlink traversal)
# CVE-2026-33671: picomatch <4.0.4 (ReDoS via crafted extglob patterns)
#   picomatch affected locations: npm/tinyglobby/picomatch, markdownlint-cli/tinyglobby/picomatch
#   No upstream fix yet: npm <=11.12.1 and markdownlint-cli 0.48.0 both bundle picomatch 4.0.3
# CVE-2026-19534: undici <6.28.1 (DoS via unrequested WebSocket subprotocol)
# CVE-2026-109383, CVE-2026-109869, CVE-2026-87018: undici <6.29.1 (TLS certificate
#   validation bypass, DoS via excessive content-encodings, DoS via TLS renegotiation)
#   npm bundles undici transitively via node-gyp ("undici": "^6.25.0"); 6.29.1 is the
#   fixed release on the 6.x line and stays within node-gyp's ^6 constraint.
# CVE-2026-59873, CVE-2026-59874, CVE-2026-73566: tar <7.5.21 (DoS via crafted archives)
# CVE-2026-140242: tar <7.5.24 (DoS via non-finite PAX header size)
#   7.5.24 is the newest 7.x and within npm's "tar": "^7.5.22". The other late-2026 tar
#   advisories are fixed only in tar 8, whose rewritten API breaks npm (see .trivyignore.yml).
# CVE-2026-102276, CVE-2026-102278, CVE-2026-14257, CVE-2026-69152: brace-expansion <5.0.12 (DoS)
# CVE-2026-69192: ip-address <10.3.1 (SSRF via inconsistent IP address parsing)
# CVE-2026-116795: re2js <2.8.7 (DoS via repeated lookbehind matching)
#   markdownlint-cli 0.50.0 -> markdownlint 0.42.0 pins re2js at exactly 2.8.6. A global
#   package ignores overrides, so its copy is replaced with 2.8.8 (newest 2.8.x).
RUN set -e && \
    NPM_NM=/usr/lib/node_modules/npm/node_modules && \
    mkdir -p /tmp/npm-patches && cd /tmp/npm-patches && \
    npm init -y --silent && \
    npm install minimatch@10.2.3 tar@7.5.24 picomatch@4.0.4 undici@6.29.1 brace-expansion@5.0.12 ip-address@10.3.1 re2js@2.8.8 --install-strategy=nested --silent && \
    rm -rf "$NPM_NM/minimatch" "$NPM_NM/tar" "$NPM_NM/undici" "$NPM_NM/brace-expansion" "$NPM_NM/ip-address" && \
    cp -r node_modules/minimatch "$NPM_NM/minimatch" && \
    cp -r node_modules/tar "$NPM_NM/tar" && \
    cp -r node_modules/undici "$NPM_NM/undici" && \
    cp -r node_modules/brace-expansion "$NPM_NM/brace-expansion" && \
    cp -r node_modules/ip-address "$NPM_NM/ip-address" && \
    find /usr/lib/node_modules -name picomatch -type d \
      -exec sh -c 'v=$(node -p "require(\"$1/package.json\").version"); [ "$v" = "4.0.3" ] && rm -rf "$1" && cp -r node_modules/picomatch "$1" && echo "Patched $1: $v -> 4.0.4"' _ {} \; && \
    find /usr/lib/node_modules -name re2js -type d -path '*/node_modules/re2js' \
      -exec sh -c 'v=$(node -p "require(\"$1/package.json\").version"); case "$v" in 2.8.[0-6]) rm -rf "$1" && cp -r node_modules/re2js "$1" && echo "Patched $1: $v -> 2.8.8" ;; esac' _ {} \; && \
    cd / && rm -rf /tmp/npm-patches && \
    npm --version && \
    node -e "console.log('minimatch: ' + require('$NPM_NM/minimatch/package.json').version)" && \
    node -e "console.log('tar: ' + require('$NPM_NM/tar/package.json').version)" && \
    node -e "console.log('undici: ' + require('$NPM_NM/undici/package.json').version)" && \
    node -e "console.log('brace-expansion: ' + require('$NPM_NM/brace-expansion/package.json').version)" && \
    node -e "console.log('ip-address: ' + require('$NPM_NM/ip-address/package.json').version)" && \
    markdownlint --version

# Configure git for shared Windows + Linux checkouts.
# When the same working tree is used from a Windows host and this Linux container,
# git would otherwise report every file as modified: Windows checks files out with
# CRLF line endings and without the POSIX executable bit. Setting these system-wide
# applies the policy to both root and the runtime user the entrypoint creates.
#   core.autocrlf=input  - treat a CRLF working tree as equal to the LF index
#                          (no spurious diff) and never write CRLF back on checkout.
#   core.filemode=false  - ignore executable-bit differences between the platforms.
RUN git config --system core.autocrlf input && \
    git config --system core.filemode false && \
    echo "git core.autocrlf=$(git config --system --get core.autocrlf)" && \
    echo "git core.filemode=$(git config --system --get core.filemode)"

# Create a workspace directory for Claude Code projects
RUN mkdir -p /workspace
RUN mkdir -p /workspace/project
WORKDIR /workspace

# Security: override vulnerable transitive dependencies before installing local packages
# CVE-2026-25547: @isaacs/brace-expansion <5.0.1 (Uncontrolled Resource Consumption)
# CVE-2026-26996, CVE-2026-27903, CVE-2026-27904: minimatch <10.2.3 (ReDoS)
# CVE-2026-26960, GHSA-qffp-2rhf-9h96: tar <7.5.10 (Hardlink path traversal)
# CVE-2026-31802: tar <7.5.11 (Drive-relative symlink traversal)
RUN echo '{"private":true,"overrides":{"@isaacs/brace-expansion":">=5.0.12","brace-expansion":">=5.0.12","minimatch":">=10.2.3","tar":">=7.5.21"}}' > /workspace/package.json

# Shared, world-readable browser cache so the gosu runtime user (and all users)
# share one copy. Inherited at runtime via the image ENV; gosu preserves it.
ENV PLAYWRIGHT_BROWSERS_PATH=/ms-playwright

# Install Playwright with TypeScript support
# This replicates your TypeScript choice and browser installation choice
# Pin TypeScript to the stable 5.x JS compiler. typescript@7 is the native Go
# preview (tsgo): it drags in @typescript/typescript-linux-* binaries whose Go
# stdlib carries HIGH CVEs we cannot patch. 5.x matches assets/playwright/package.json.
RUN npm install @playwright/test typescript@^5 @types/node

# Install the Chromium browser into the shared path and make it readable/traversable
# for non-root users (go+rX = read + dir-traverse, no write).
RUN npx playwright install chromium && chmod -R go+rX /ms-playwright && \
    ln -sfn "$(ls -d /ms-playwright/chromium-[0-9]*)" /ms-playwright/chromium-current

# Install system dependencies for the Chromium browser
RUN npx playwright install-deps chromium

# Install Playwright MCP server
RUN npm install -g @playwright/mcp@latest

# Verify Playwright MCP installation
RUN npx @playwright/mcp --version || echo "Playwright MCP installed"

# Create a templates directory for Playwright files that will be copied at runtime
RUN mkdir -p /workspace/playwright-templates

# Copy Playwright template files to a staging area
COPY assets/playwright/example.spec.ts /workspace/playwright-templates/example.spec.ts
COPY assets/playwright/playwright.config.ts /workspace/playwright-templates/playwright.config.ts
COPY assets/playwright/package.json /workspace/playwright-templates/package.json

# Set appropriate permissions
RUN chown -R www-data:www-data /workspace

# Create Claude config directory
RUN mkdir -p /root/.claude

# Copy LICENSE file for license compliance
COPY LICENSE.md /workspace/LICENSE.md

# Copy CLAUDE.md with Docker-in-Docker instructions to root
COPY assets/CLAUDE.md /workspace/CLAUDE.md

# Copy MCP configuration to workspace (container scope)
# This allows users to mount their own ~/.claude.json with just their API key
# while still having MCP servers configured in the container
# Projects can add additional MCP servers via .claude/.mcp.json
COPY assets/mcp.json /workspace/.mcp.json

# Copy .claude dir to root to share common commands across all Claude Code instances
COPY assets/.claude /workspace/.claude

# Bake a backup copy of the Claude Code plugin marketplace (workflow skills and
# agents, branch beacon). The entrypoint replaces it with the latest commit at
# every container start and falls back to this copy when the fetch fails.
ARG CLAUDE_PLUGINS_REPO=https://github.com/wraithrmm/claude-workflow.git
ARG CLAUDE_PLUGINS_REF=main
COPY assets/install-claude-plugins.sh /usr/local/bin/install-claude-plugins
RUN chmod +x /usr/local/bin/install-claude-plugins && \
    CLAUDE_PLUGINS_REPO="$CLAUDE_PLUGINS_REPO" CLAUDE_PLUGINS_REF="$CLAUDE_PLUGINS_REF" install-claude-plugins --bake > /dev/null && \
    chmod -R a+rX /opt/claude-plugins

# Copy entrypoint script
COPY assets/entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

# Copy claude-unsafe script for YOLO mode (--dangerously-skip-permissions)
# This runs Claude as a non-root user to bypass the root privilege check
COPY assets/claude-unsafe /usr/local/bin/claude-unsafe
RUN chmod +x /usr/local/bin/claude-unsafe

# Wrap claude so every session adds the mounted project with --add-dir, loading its
# agents, skills, commands, CLAUDE.md and .claude/rules/ (sessions start in /workspace,
# where Claude Code would not discover them). /usr/local/bin precedes the npm-installed
# /usr/bin/claude on PATH, so `claude update` leaves the wrapper in place.
COPY assets/claude-wrapper /usr/local/bin/claude
RUN chmod +x /usr/local/bin/claude
ENV CLAUDE_CODE_ADDITIONAL_DIRECTORIES_CLAUDE_MD=1

# Set entrypoint
ENTRYPOINT ["/entrypoint.sh"]
