# Fedora / bootc notes for the Language & Region plug

On `fedora-bootc` images `/usr` is read-only at runtime, so this plug **never installs or removes
packages**. It only switches between locales that were baked into the image at build time:

* System language and formats: `org.freedesktop.locale1` (`systemd-localed`)
* Per-user language and formats: `org.freedesktop.Accounts.User` (`accountsservice`) and
  the `org.gnome.system.locale` GSettings key
* Available languages/regions: whatever `locale -a` reports (via `Gnome.Languages.get_all_locales`)

## Locales that must be present in `os-image`

Fedora ships compiled locale data in `glibc-langpack-*` packages. Every language you want users
to be able to select needs its langpack installed in the image, for example in `os-image/Containerfile`:

```dockerfile
RUN dnf install -y \
      glibc-langpack-en glibc-langpack-de glibc-langpack-fr glibc-langpack-es \
      glibc-langpack-it glibc-langpack-pt glibc-langpack-nl glibc-langpack-pl \
      glibc-langpack-ru glibc-langpack-uk glibc-langpack-tr glibc-langpack-sv \
      glibc-langpack-ja glibc-langpack-ko glibc-langpack-zh glibc-langpack-ar \
      glibc-langpack-he glibc-langpack-hi
```

Or, if image size is not a concern, install `glibc-all-langpacks` (about 100 MB larger) and
the plug will offer every locale glibc knows.

Translations of applications are separate (`*-langpack` / `*.mo` files shipped by each package).
Fedora's RPM `%_install_langs` default of `all` keeps these, so nothing else is required.
With `glibc-minimal-langpack` only (the bootc base default), the plug lists English only.

## Pre-installed input/spell-check data

Optional but recommended per language: `hunspell-<lang>` and `ibus-*` input methods
(`ibus-libpinyin`, `ibus-anthy`, `ibus-hangul`, ...), which are likewise image-time packages.
