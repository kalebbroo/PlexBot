# Docker Deployment Guide

## Overview

PlexBot runs in two Docker containers. The bot uses .NET 10 and Lavalink runs the Java audio server.

## Prerequisites

- Docker Engine 20.10+
- Docker Compose v2+
- Git

## Project Structure

```
PlexBot/
├── Install/Docker/
│   ├── dockerfile              # Multi-stage .NET 10 build
│   ├── docker-compose.yml      # Orchestrates PlexBot + Lavalink
│   ├── lavalink.base.yml       # Base Lavalink settings
│   ├── lavalink.application.yml  # Generated Lavalink settings
│   ├── startup.sh              # Container entrypoint
│   └── plugins/                # Lavalink plugins (added by extensions)
├── .env                        # Secrets (tokens, passwords)
├── config.fds                  # Application settings (auto-created if missing)
└── logs/                       # Persisted log files
    └── lavalink/               # Lavalink logs
```

## Docker Compose Services

### PlexBot Service

- **Image**: Built from `Install/Docker/dockerfile`
- **Container name**: `PlexBot`
- **Depends on**: Lavalink (Compose starts the Lavalink container first)
- **Volumes**:
  - `../../` → `/source` (project root for live source access)
  - `../../data` → `/app/data` (persistent data)
  - `../../logs` → `/app/logs` (bot logs)
  - `../../.env` → `/app/.env` (secrets)
  - `../../Images` → `/app/Images` (player assets)
  - `config.fds` is auto-managed by `startup.sh` — copies your custom config from the project root if it exists, otherwise creates one from the template
- **Network**: `plexbot-network` (bridge)

### Lavalink Service

- **Image**: `ghcr.io/lavalink-devs/lavalink:4.3.0` (Ubuntu, Java 17)
- **Container name**: `LavaLink`
- **Ports**: `2333:2333` (configurable via `LAVALINK_SERVER_PORT` in `.env`)
- **Volumes**:
  - `lavalink.application.yml` → Lavalink config
  - `plugins/` → Lavalink plugins
  - `../../logs/lavalink` → Lavalink log files (persisted)
- **Network**: `plexbot-network` (bridge)

## Dockerfile

The build uses a multi-stage .NET 10 SDK image. The installers pull the current SDK image before rebuilding. The build also copies yq 4.55.1 from its multi-platform image, matching the installers' config generator.

**Build stage**: Restores and publishes the .NET project
```dockerfile
FROM mcr.microsoft.com/dotnet/sdk:10.0 AS build
WORKDIR /source
COPY . .
RUN dotnet restore PlexBot.csproj
RUN dotnet publish PlexBot.csproj -c Release -o /app
```

**Runtime stage**: Uses the SDK image (not just runtime) to support live source rebuilds. Installs font packages for SkiaSharp text rendering:
- `fonts-dejavu`, `fonts-liberation` — Latin text
- `fonts-noto`, `fonts-noto-cjk`, `fonts-noto-color-emoji` — CJK characters and emoji
- `fonts-ipafont-gothic`, `fonts-ipafont-mincho` — Japanese text

## Container Management

### Viewing Logs

```bash
# Both services
docker-compose logs

# Follow PlexBot logs
docker-compose logs -f plexbot

# Follow Lavalink logs
docker-compose logs -f lavalink
```

Bot logs are also saved to `logs/` and Lavalink logs to `logs/lavalink/` on the host.

### Start / Stop / Restart

```bash
docker-compose up -d          # Start
docker-compose down            # Stop
docker-compose restart plexbot # Restart just the bot
docker-compose up -d --build   # Rebuild and restart
```

### Check Status

```bash
docker-compose ps    # List containers
docker stats         # Resource usage
```

## Updating

Pull the latest code, then regenerate the Lavalink configuration and rebuild:

```bash
git pull
Install/start.sh --build
```

On Windows, rerun `Install\win-install.bat`. Both commands download the plugin version listed in the generated config.

### YouTube plugin upgrade

When the optional YouTube extension is enabled, the config generator upgrades its legacy 1.18.2 dependency to [2.0.0-rc.1](https://github.com/lavalink-devs/youtube-source/releases/tag/2.0.0-rc.1). OAuth stays off by default. The generator carries a legacy enabled refresh token into `plugins.youtube.oauth.tv` as a list and carries legacy enabled sign-in without a token into `plugins.youtube.oauth.initialize: TV`.

If you manage your own Lavalink 2.0.0-rc.1 plugin config, set `oauth.tv` or `oauth.vr` to a list of refresh tokens for the corresponding client. To start device sign-in, set `oauth.initialize` to `TV` or `VR`. After sign-in, store the refresh token in the corresponding list, remove `initialize`, and restart Lavalink. Keep tokens out of Git. See the [YouTube plugin configuration](https://github.com/lavalink-devs/youtube-source/tree/2.0.0-rc.1#using-oauth-tokens).

## Performance Tuning

Two optional settings in `docker-compose.yml` help with audio stuttering:

### JVM Garbage Collection

Uncomment `_JAVA_OPTIONS` in `.env` to switch Lavalink's JVM to ZGC:
```env
_JAVA_OPTIONS=-XX:+UseZGC -Xms256m -Xmx512m
```

### CPU Pinning

Uncomment `cpuset` and `cpu_shares` in `docker-compose.yml` to reserve CPU cores for Lavalink:
```yaml
cpuset: "0,1"
cpu_shares: 2048
```

See the [README Performance Tuning](../../README.md#performance-tuning-audio-stuttering-fix) section for details.

## Remote Lavalink

To use a Lavalink server running on a different machine, update `.env`:

```env
LAVALINK_HOST=192.168.1.100
LAVALINK_SERVER_PORT=2333
LAVALINK_SERVER_PASSWORD=mypassword
LAVALINK_SECURE=false
```

Then remove or comment out the `lavalink` service and `depends_on` block in `docker-compose.yml`.

## System Requirements

| Resource | Minimum |
|----------|---------|
| CPU | 2 cores |
| RAM | 2 GB |
| Disk | 1 GB free |
| Network | Stable connection to Discord and Plex |

## Security

- Store all tokens and passwords in `.env` — never in `docker-compose.yml` or code
- Don't expose the Lavalink port publicly unless you need remote access
- `.env` is `.gitignore`d — never commit it

## Troubleshooting

See the [Troubleshooting Guide](../Guides/Troubleshooting.md) for common issues.

## Additional Resources

- [Installation Guide](./Installation.md)
- [Configuration Guide](./Configuration.md)
- [Docker Documentation](https://docs.docker.com/)
