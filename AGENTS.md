# Opus Play

## Upstream is required

Opus Play is a fork of [Bloodify](https://github.com/awesamarth/bloodify). Every clone must keep it as the `upstream` remote. If `git remote -v` doesn't show it:

    git remote add upstream https://github.com/awesamarth/bloodify.git

- Keep Bloodify's file, folder and package names, and keep changes to its own files small, so that its updates still merge.
- Merge `upstream/main` on a separate branch, and into `main` only once `app/bloodify/check.sh` passes. Steps: [dj/README.md](dj/README.md#keeping-up-with-bloodify).
- Never push to `upstream`.
