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

PlexBot uses [youtube-source 2.0.0-rc.1](https://github.com/lavalink-devs/youtube-source/tree/2.0.0-rc.1#available-clients). The installer migrates the provider's 1.18.2 pin and its original client order. MUSIC handles music searches. ANDROID_VR tries playback first, followed by WEB and WEBEMBEDDED. A legacy TV-first setup keeps TV after ANDROID_VR. Other custom client lists take precedence.

For existing installs, update the extension separately to get its latest notices and plugin version logging. If you edited its fragment, save your custom settings privately and reconcile them before pulling.

```bash
git -C Extensions/PlexBot-YouTube-MusicProvider pull --ff-only
```

### Android VR sign-in

OAuth is optional. Use an eligible dedicated account. [Upstream warns](https://github.com/lavalink-devs/youtube-source/tree/2.0.0-rc.1#using-oauth-tokens) that using OAuth can result in account restrictions. Sign-in cannot guarantee playback.

1. Enable YouTube in `config.fds`. Open [YouTube](https://www.youtube.com/) in a browser and check the account under the profile picture. Google can show the development account in Gmail while YouTube still uses a different account. Use **Switch account** or **Add account** if needed. Check a public video and the problem video with that account.
2. In the project root's `.env`, set `PLUGINS_YOUTUBE_OAUTH_INITIALIZE=VR`. Remove any legacy initialization setting from the provider fragment.
3. Recreate the containers with `Install/start.sh --build` or `Install\win-install.bat`. Follow the device instructions in `docker logs -f LavaLink` privately. Select the same dedicated account on Google's consent screen. Keep the code, logs and refresh token private.
4. Remove the initialization line. Set `PLUGINS_YOUTUBE_OAUTH_VR_0` in `.env` to the returned VR refresh token. Recreate the containers again to load the new environment. A restart alone keeps the previous environment.
5. Check for the VR token load and a successful refresh in Lavalink's startup log. Confirm that `ANDROID_VR` is the first playback client. `MUSIC` appears as `WEB_REMIX` and handles searches. Wait until the bot and Lavalink node are ready. Use `/play` with a public link, then the problem link. Check for advancing playback and any subsequent skip.

### Optional TV fallback

TV needs its own authorization. Keep the VR token, set `PLUGINS_YOUTUBE_OAUTH_INITIALIZE=TV` and repeat the device flow above for **YouTube on TV**. Remove the initialization line and save the new token as `PLUGINS_YOUTUBE_OAUTH_TV_0`. To enable TV after Android VR, use this example in `.env` and recreate the containers.

```dotenv
PLUGINS_YOUTUBE_CLIENTS=MUSIC,ANDROID_VR,TV,WEB,WEBEMBEDDED
```

This replaces the entire client list. Preserve any custom entries you need. Check for `ANDROID_VR` followed by `TVHTML5` in the startup log. `WEBEMBEDDED` appears as `WEB_EMBEDDED_PLAYER`. Keep a client capable of video lookup because TV only handles playback. Remove the client override to return to the generated list.

Legacy enabled tokens migrate to `oauth.tv`, and legacy enabled sign-in without a token initializes TV. For a remote server configure the corresponding `plugins.youtube.oauth.vr` or `tv` list on that server.

See [YouTube playback failures](../Guides/Troubleshooting.md#youtube-playback-failures) for client-specific errors.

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
