# xq-sdlc hooks (source)

Shell hook scripts for the stage gate ([#20](https://github.com/ExperienceQuality/xq-sdlc/issues/20), [#21](https://github.com/ExperienceQuality/xq-sdlc/issues/21)) and approval lock ([#24](https://github.com/ExperienceQuality/xq-sdlc/issues/24)) will live here.

`hooks.json` in this directory lists hook entries merged into the consumer repo’s `.claude/settings.json` by `install.sh`. Until those hooks ship, the file contains an empty `hooks` object and install skips registration with a summary note.

Scripts are installed to `.claude/hooks/xq-sdlc/` in consumer repos.