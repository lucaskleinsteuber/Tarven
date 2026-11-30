# Tarven Server with Docker

For a NAS or a computer that already runs Docker. On a plain Ubuntu or Debian PC, the
[one-line install](LINUX_SERVER.md#installing-and-updating) is simpler and adds power saving and
updates from the app.

The image is built on your own computer from the newest stable server release on GitHub; the
download is checked against the release's `SHA256SUMS` and its minisign signature. ffmpeg, which lets browsers play MKV and
other files, comes from Debian. Subtitles from speech and translated subtitles use Tarven's own
whisper.cpp and llama.cpp from the release, the same as on any Linux and on the Mac (their models
are downloaded into `/data` only when the owner asks; releases from before them fall back to
Debian's whisper.cpp). Intel/AMD (amd64) and ARM (arm64) are supported.

## Start

Save [`compose.yaml`](../../packaging/docker/compose.yaml) in a new folder and change the media
folder in it (the left side of `/srv/media:/media:ro`) to where your movies and shows are. Then:

```sh
docker compose up -d
docker compose logs tarven   # where to set it up, and the one-time setup code
```

A new server opens to the home network at once. Its output shows the address and a one-time
setup code: open `https://tarven.local:43111` (or `https://<host>:43111`) on any computer, phone or
tablet at home, type the code and set everything up there
([details](../apps/WEB_APP.md#setting-up-a-new-server)). The host's network lets the server announce
`tarven.local` over Bonjour; a second Tarven server takes `tarven-2.local`. The code lasts a day,
and only those who may run `docker` see it; `docker compose exec tarven tarven setup-code` shows it
again. `TARVEN_SERVER_NAME` in the environment names the server.

To set it up in the terminal instead, run `docker compose run --rm tarven setup` once before the
first start; it asks for the owner's name and the Server Password (twice).

## Connect devices and add media

Everything here works in the browser too. The commands are for those who prefer them; each asks for the owner's name and Server Password; the first one also sets the owner's
viewing PIN.

```sh
docker compose exec tarven tarven pair                 # a code to type on a new device (any app or browser)
docker compose exec tarven tarven library add --kind automatic --path /media
docker compose exec tarven tarven library scan --all
```

Inside the container your media folder is `/media`, mounted read-only: Tarven only reads it.

## Updating

```sh
docker compose build --pull --no-cache && docker compose up -d
```

builds the image again from the newest stable release. Accounts, library, progress and settings
stay in the `tarven-data` volume (a compose file from before the rename keeps its `aurelia-data` volume; see [RENAMED.md](../release/RENAMED.md)). `--build-arg TARVEN_BUILD=175` builds a particular signed release (Tarven builds; Aurelia builds before the rename can't be chosen here, and unsigned ones are refused).

## Good to know

- **Network.** `network_mode: host` lets Macs, Apple TVs and phones find the server by themselves.
  Without it, publish port `43111` and enter the server's address in the apps.
- **No power saving or app updates.** The container keeps running; the server's sleep and update
  settings in the Mac app are for the Linux package. Stop the container to save power.
- **Not as root.** The container starts as root only to hand the data folder to the user
  `tarven`; the server itself always runs as `tarven`.
- **Video chip.** Converting for browsers and for apps set to a streaming quality is much faster on
  a video chip. For Intel or AMD graphics, uncomment `devices` and `group_add` in `compose.yaml`
  and put in the number `getent group render | cut -d: -f3` prints; the image already has the
  VA-API drivers. For an Nvidia card, install the NVIDIA Container Toolkit and add
  `gpus: all` to the service. **Settings → Server → Video Conversion** in the browser app shows
  which encoder the server uses and, if a chip isn't usable, what is missing.
- **Forgot the owner's PIN or the Server Password?** Stop the server and set a new one:
  `docker compose stop`, then `docker compose run --rm tarven reset-pin` (or `reset-password`),
  then `docker compose up -d`. It asks for the new value twice; paired devices stay signed in.
- **Away from home**, see [Watching away from home](REMOTE_ACCESS.md).
