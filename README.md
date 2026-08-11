# Editor Multi-Root Dev Container

A starting point for working on IETF drafts. Each draft repository from the
[`rfc-editor-drafts`](https://github.com/rfc-editor-drafts) organisation is
cloned into this directory as a folder, and VS Code opens all of them at once as
a single multi-root workspace running inside a shared dev container that already
has the editing toolchain installed.

The scripts here automate the four things you actually do: set the folder up,
add drafts to it, open it, and refresh the container when the base image
changes.

## Requirements

Everything runs on the **host**, not inside the dev container:

| Tool | Needed for |
| --- | --- |
| [Docker](https://docs.docker.com/get-started/get-docker/) | running the dev container |
| [VS Code](https://code.visualstudio.com/) with the [Dev Containers](https://marketplace.visualstudio.com/items?itemName=ms-vscode-remote.remote-containers) extension, and `code` on your `PATH` | opening the workspace |
| [GitHub CLI](https://cli.github.com/) (`gh`), authenticated with `gh auth login` | `add-repo.sh` |
| [Dev Containers CLI](https://github.com/devcontainers/cli) (`devcontainer`) | `refresh-devcontainer.sh` |

The Dev Containers CLI can be installed from VS Code: press <kbd>F1</kbd> and
run **Dev Containers: Install devcontainer CLI**.

## Getting started

Make an empty folder to hold your drafts, then run the setup script inside it:

```sh
mkdir ietf-drafts && cd ietf-drafts
wget -O - https://raw.githubusercontent.com/rfc-editor-drafts/editor-start/refs/heads/main/setup.sh | sh
```

Add a draft and open it:

```sh
./add-repo.sh draft-ietf-dnsop-structured-dns-error
./start.sh
```

VS Code opens the workspace in the dev container. The first launch builds the
container and takes a few minutes; later launches are quick.

## The flow

```
setup.sh                 once, in a new empty folder
   │
   ▼
add-repo.sh              once per draft you want to work on
   │
   ▼
start.sh                 every time you want to open the workspace
   │
   ▼
refresh-devcontainer.sh  when the base image has been updated

teardown.sh              when you want the container and its disk space back
```

## The scripts

### `setup.sh`

Unpacks this toolkit into the current directory. Normally you never run it from
a checkout — you pipe it straight from GitHub, as shown above.

It confirms the directory with you before writing anything, warns if the
directory is not empty (empty is recommended, but not required), and lists
exactly which existing files would be overwritten so you can back out. Contents
are downloaded as a tarball rather than cloned, so there is **no `.git` folder
and the result is not a git repository** — only the draft repositories inside it
are.

Add `-y` to accept the prompts without being asked:

```sh
wget -O - https://raw.githubusercontent.com/rfc-editor-drafts/editor-start/refs/heads/main/setup.sh | sh -s -- -y
```

### `add-repo.sh`

Clones one draft repository and adds it to the workspace.

```sh
./add-repo.sh                    # prompts for the repository name
./add-repo.sh draft-ietf-foo     # or pass it as an argument
```

Given a repository name, it runs `gh repo clone rfc-editor-drafts/<name>` and
adds a matching entry to the `folders` list in `workspace.code-workspace`. A
pasted URL or `rfc-editor-drafts/draft-ietf-foo` works too — only the last path
segment is used.

Re-running it for a draft you already have is safe: an existing folder is not
re-cloned, and a draft already listed in the workspace file is not added twice.

If you already have the workspace open in VS Code, the new folder appears as
soon as the workspace file is saved — no reload needed.

### `start.sh`

Opens `workspace.code-workspace` in VS Code, inside the dev container:

```sh
./start.sh
```

It builds the `vscode-remote://dev-container+…` URI that the Dev Containers
extension understands, from the path of the current directory, and hands it to
the `code` CLI. **Run it from this directory** — it uses `$PWD` to work out
which folder the dev container belongs to.

### `refresh-devcontainer.sh`

Rebuilds the dev container from scratch against the newest base image — the
terminal equivalent of **Dev Containers: Rebuild Container Without Cache**.

```sh
./refresh-devcontainer.sh              # rebuild, then reopen the workspace
./refresh-devcontainer.sh --no-open    # rebuild only
```

It does three things: pulls the image named in `.devcontainer/devcontainer.json`,
runs `devcontainer up --remove-existing-container --build-no-cache`, and then
reopens the workspace via `start.sh`.

The pull is the important part. A no-cache rebuild of an image-based dev
container rebuilds the layers that install the features, but does **not** re-pull
the base image, so without the explicit `docker pull` you would rebuild against
a stale local copy.

Run it on the host. If a VS Code window is currently attached to this container,
it loses its connection while the container is replaced.

### `teardown.sh`

Stops and deletes the dev container for this folder, and the images that were
built for it — several GB, typically.

```sh
./teardown.sh                  # container + the images built for it
./teardown.sh --keep-images    # container only
./teardown.sh --all            # also remove the pulled base image
./teardown.sh -y               # do not ask for confirmation
```

It finds the container by the `devcontainer.local_folder` label that VS Code and
the Dev Containers CLI stamp on it, so it only ever touches this project. It
lists exactly which containers and images it is about to remove, and asks before
removing anything.

Nothing in this directory is affected: your drafts, `workspace.code-workspace`
and `.devcontainer` all stay as they are. Run `./start.sh` afterwards to build
the container again from scratch.

## What's in here

### `workspace.code-workspace`

The multi-root workspace file. Its `folders` list is what `add-repo.sh` edits:

```json
{
	"folders": [
		{ "path": "draft-ietf-dnsop-structured-dns-error" }
	],
	"settings": {}
}
```

The paths are relative, so they resolve against `/workspace` inside the
container and against this directory on the host. You can edit this file by hand
to remove a draft or reorder the list; removing an entry does not delete the
cloned folder.

### `.devcontainer/devcontainer.json`

The dev container definition. It is based on the prebuilt
`ghcr.io/rfc-editor-drafts/rfced-base:latest` image, mounts this directory at
`/workspace`, and adds Zsh, Node, and Git through dev container features. It
also installs the VS Code extensions used for draft work, including
DraftForge RPC, the EditorConfig and YAML extensions, and a few editing
conveniences.

To change the toolchain, edit this file and run `./refresh-devcontainer.sh`.

## Notes

- Run the scripts from the host, in this directory. They are not meant to be run
  from a terminal inside the dev container; `refresh-devcontainer.sh` and
  `teardown.sh` check for this and refuse.
- The draft folders are ordinary git clones. Use git in them as usual, from
  either the host or the container terminal.
- This folder itself is deliberately not a git repository, so your drafts and
  local layout are never mixed up with the toolkit's own history.
