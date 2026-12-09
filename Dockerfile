# OpenClaw POC
# Ubuntu 24.04, Node 24, Chrome stable (DEB), OpenClaw, Python 3
FROM ubuntu:24.04

ENV DEBIAN_FRONTEND=noninteractive
ENV TZ=Asia/Kolkata

# Base system dependencies + Playwright/Chromium browser deps
RUN apt-get update && apt-get install -y \
    curl \
    wget \
    gnupg \
    ca-certificates \
    git \
    build-essential \
    python3 \
    python3-pip \
    python3-venv \
    # Playwright/Chromium browser dependencies
    libnss3 \
    libatk1.0-0t64 \
    libatk-bridge2.0-0t64 \
    libcups2t64 \
    libdrm2 \
    libxkbcommon0 \
    libxcomposite1 \
    libxdamage1 \
    libxrandr2 \
    libgbm1 \
    libpango-1.0-0 \
    libcairo2 \
    libasound2t64 \
    libxshmfence1 \
    libx11-xcb1 \
    fonts-liberation \
    xdg-utils \
    && rm -rf /var/lib/apt/lists/*

# Install Google Chrome stable via DEB (re: AppArmor issues caused by Playwright's bundled Chromium in some Linux distros)
RUN wget -q -O /tmp/chrome.deb https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb \
    && apt-get update \
    && apt-get install -y /tmp/chrome.deb \
    && rm /tmp/chrome.deb \
    && rm -rf /var/lib/apt/lists/*

# Install Node.js 24
RUN curl -fsSL https://deb.nodesource.com/setup_24.x | bash - \
    && apt-get install -y nodejs \
    && rm -rf /var/lib/apt/lists/*

# Install OpenClaw globally
RUN npm install -g openclaw@latest

# Create dedicated openclaw user and workspace
RUN useradd -m -s /bin/bash openclaw \
    && mkdir -p /srv/openclaw/workspace \
    && chown -R openclaw:openclaw /srv/openclaw

# Add local pip bin to PATH (OpenClaw installs Python packages here)
ENV PATH="/home/openclaw/.local/bin:${PATH}"

# Copy entrypoint
COPY scripts/entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod +x /usr/local/bin/entrypoint.sh

WORKDIR /srv/openclaw/workspace

# Gateway + Control UI on 18789, app ports for whatever OpenClaw builds
EXPOSE 18789 5173 8000 8001

USER openclaw
CMD ["/usr/local/bin/entrypoint.sh"]
