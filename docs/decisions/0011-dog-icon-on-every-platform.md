# 0011 — One dog icon on every platform

- **Status:** accepted
- **Date:** 2026-12-17

## Context

[Decision 0009](0009-optional-native-mac-themes.md) gave the Mac app an
invented dog with a melting curl and left Android's launcher artwork alone.
The iPhone port then reused Android's hand-authored droplet vector for its
own icon, so the three platforms disagreed. The user asked for the dog
everywhere.

## Decision

One master, `macos/Artwork/MeltoramaIcon.png`, is the icon artwork on all
three platforms. It stays the opaque 1254-pixel square with its prompt,
provenance, license and hash in
[the artwork README](../../macos/Artwork/README.md).

- **Mac:** unchanged. `scripts/generate-macos-icon.swift` fills the ten
  iconset slots at build time.
- **Android:** `scripts/generate-android-icon.swift` renders three layers per
  density into `app/src/main/res/mipmap-*/`. The background is a blurred,
  darkened wash of the photo, so neither the launcher's mask nor its parallax
  can reveal an edge. The foreground is the sharp photo inside the 72dp a
  mask shows. The monochrome layer is a silhouette whose alpha separates the
  warm fur, tongue and curl from the green garden. The hand-authored droplet
  vectors and the icon backdrop colour are retired.
- **iPhone:** `ios/generate.py` pipes the master through `ios/Icon.swift`,
  which resamples it into the opaque 1024-pixel square iOS requires.

## Consequences

Android's icon is no longer a vector. Its layers are generated PNGs, so
changing the master means rerunning the generator and committing the result;
nothing in CI regenerates or verifies them, because the Android job has no
Swift toolchain. A stale layer is a review-time catch, not a build failure.

Themed icons lose the droplet's clean silhouette. The matte is derived from
the photo's colours, so it reads as a dog head rather than a crisp shape, and
a circular mask clips the outer part of the curl that the square Mac icon
keeps.

The photo cannot serve anything that needs a small flat single-colour mark,
such as a notification icon; those still need drawn artwork.
