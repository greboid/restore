# restore

Restores the Forgejo instance from its backup and GHCR image mirrors, then rebuilds
its package registry and images from source.

While Forgejo is down, this repository is at https://github.com/greboid/restore.

## Restoring Forgejo

Needs an x86_64 host with docker or podman, a copy of `servers/stacks` and the
credentials of the restic repository.

1. Pull the images from their GHCR mirrors under the names the stacks use:

   ```sh
   ./restore-images.sh stacks/git stacks/backups
   ```

2. Fetch the latest dump:

   ```sh
   dir=/backups/staging/git-forgejo-1_git_forgejo-dumps__dumps/dumps
   restic restore "latest:$dir" --path "$dir" --target .
   ```

3. Restore it into new volumes for the `git` stack:

   ```sh
   ./restore-forgejo.sh stacks/git forgejo-dump.tar
   ```

   This leaves Forgejo running without outbound access. Check the data before
   going on: once it has access it pushes to its mirrors, and an old dump would
   overwrite newer commits on GitHub.
4. Make sure the old instance is off, run `./restore-forgejo.sh --finish` and
   start the stack.

The dump has no packages, so the registry is empty afterwards. Its signing keys
are kept.

## Rebuilding the packages and images

`bootstrap.sh` builds what a stack in `servers/stacks` runs, its runner's job image
included, on any machine with curl and podman or docker, and publishes it for the
release `packages/alpine-release` names. depbot reads the images from the stack and
plans the packages from them, so there is no list to maintain. Images from outside
the `containers` organisation are not built.

Forgejo must already be running with its repositories restored, see
[Restoring Forgejo](#restoring-forgejo).

`git.mouse-lake.ts.net` has to lead to the restored instance in DNS, with a valid
certificate, which `serve` of the `git` stack provides. An entry in `/etc/hosts` is
not enough, as the build sandbox does not read it.

Create a token on the host of the instance. This needs no login, so it works before
the OIDC provider is back:

```sh
docker exec git-forgejo-1 /usr/bin/forgejo admin user generate-access-token \
  --username greboid --token-name bootstrap --scopes write:package,write:repository --raw
```

`write:repository` is only used to start `bootstrap.yml`. Delete the token afterwards.

1. On an arm64 machine, publish the aarch64 packages of the `armrunner` stack and
   of its host, `pi-host`. This comes first as the runner images are published for
   both architectures at once, and fail with `does not offer` without them:

   ```sh
   USERNAME=greboid PASSWORD=<token> ./bootstrap.sh
   ```

2. On an x86_64 machine, run the same command. It publishes the x86_64 packages
   and the images of the `git` stack, Forgejo and its runner included.
   It then starts `bootstrap.yml` of `packages/alpine-release`.
3. Make sure a runner is up. `bootstrap.yml` builds every unarchived recipe the
   registry lacks, stops before the runner's 3 hour job limit and publishes what it
   built. Run it again by hand until nothing is listed as failed or out of time.
4. Run the `build` workflows of the other containers and of the OS images.

To log in to the web page before the OIDC provider is back, set a password with
`forgejo admin user change-password --username greboid --password ...` in the same
container.

Packages already in the registry are skipped, so the script can be rerun. If the
instance has a new package key, the script stops and says which key to replace
in `containers/alpine-runner`.

To add an arm64 runner to a working instance, do step 1, then run the `build`
workflows of the stack's images. The x86_64 runner assembles both architectures
from the published packages, without emulation.

`check.yml` of `packages/alpine-release` checks daily that an empty registry could
be filled and that the images are mirrored. It has its own copy of the default
stacks and extra packages of `bootstrap.sh`.
