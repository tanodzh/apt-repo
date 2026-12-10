# apt-repo

One signed apt repository for all of tanodzh's packages, served from GitHub
Pages at <https://tanodzh.github.io/apt-repo/>.

## On a box

List only the components the box needs:

```sh
curl -fsSL https://tanodzh.github.io/apt-repo/keyring.asc -o /etc/apt/keyrings/tanodzh.asc
echo "deb [signed-by=/etc/apt/keyrings/tanodzh.asc] https://tanodzh.github.io/apt-repo/ stable govor" > /etc/apt/sources.list.d/tanodzh.list
apt-get update
```

## How it works

- `pool/<component>/` holds the packages. Each directory is one component
  (`govor`, `vitallis2`, ...) of the one suite, `stable`.
- Producers (each project's release pipeline) **only add .debs** to their own
  `pool/<component>/` and push to `main`. They never touch anything else.
- Every push to `main` runs `.github/workflows/publish.yml`: it builds the
  indexes for every component and architecture (`scripts/build-site.sh`),
  signs them, and deploys the site to Pages. The signing key exists only
  here, as the secret `APT_SIGNING_KEY`. Its public half is
  `keys/tanodzh-apt.asc`.
- Architectures: `amd64 arm64 armhf i386`. Each index holds that
  architecture's packages plus the `Architecture: all` ones.

## Adding a producer

1. Create an SSH deploy key with write access on this repo (Settings →
   Deploy keys) and store its private half in the producer repo as the secret
   `APT_REPO_DEPLOY_KEY`.
2. In the producer's release job: clone this repo with that key, copy the
   new .debs into `pool/<component>/`, commit, and push. If the push is
   rejected because someone else pushed first, fetch the newest `main`, reset
   onto it, add the .debs again and push again (govor's `release.yml` does
   this).

## Limits

- GitHub rejects files over 100 MB, so no single .deb may exceed that.
- Pages sites are capped at 1 GB, and git keeps every .deb ever added. Old
  versions will need pruning (and the history squashing) as the pool grows.
