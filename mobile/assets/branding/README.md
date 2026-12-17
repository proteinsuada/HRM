# PG Management branding

The app uses a white PG monogram with a mint accent on a royal blue background.
The display name is **PG Management**. Firebase app IDs, Android application ID,
Dart package names and database identifiers remain the existing technical IDs.

- `pg-management-logo.png`: original full-bleed square artwork; used in Flutter,
  legacy Android launchers, iOS and Web icons.
- `pg-management-adaptive.png`: opaque artwork with a smaller central mark and
  extra margins for Android adaptive launcher masks.
- `../../tools/generate-brand-icons.ps1`: creates platform PNG sizes from these
  two masters using Windows System.Drawing; it does not redesign the artwork.

From `mobile`, regenerate platform assets with:

```powershell
.\tools\generate-brand-icons.ps1
```

Flutter uses `AppBrand` and `BrandMark` for its name and logo. Android 8+ uses an
adaptive icon with extra margins to preserve the monogram under launcher masks.
iOS icons are opaque RGB PNGs; iOS builds require macOS/Xcode.

Generated on 2026-12-17 with the built-in **image_gen** tool, without a fallback
CLI or external API key. Original prompts follow for reproducibility.

## Logo prompt

```text
Use case: logo-brand.
Asset type: final production square mobile application icon for "PG Management", an internal workforce, sales staff and attendance management application.
Primary request: design an original, polished, memorable PG monogram suitable for an Android home screen icon.
Subject: bold custom geometric white letterforms "PG", optically balanced and tightly composed as a single distinctive mark; subtly interlocking rounded geometry suggests a connected team and organized workflow. P and G must both be unmistakable at 48 pixels. A restrained small mint-turquoise accent integrated into the G adds identity.
Style: precise flat vector-like graphic, professional, contemporary, friendly; smooth clean edges and consistent visual weight.
Composition: one icon only, square 1:1 canvas. Full-bleed saturated royal blue background close to #2563EB, with a very subtle darker blue transition toward the lower right. Central monogram entirely within the middle 58% of the canvas in both dimensions so Android circular and squircle masks cannot crop it. Strong, substantial lettering with clear negative space.
Text verbatim: "PG" only. No other text, no wordmark, no slogans.
Constraints: solid opaque full-bleed background all the way to all four square corners. Do not draw an outer rounded-square container; the operating system will provide its own mask. No borders, no shadows outside the mark, no 3D, no bevels, no mockups, no photographs, no watermarks, no extra tiny icons or decoration. High contrast and excellent small-size readability. Deliver a single finished icon, not a presentation sheet.
```

## Adaptive icon prompt

```text
Use case: precise-object-edit.
Edit target: the referenced opaque square PG logo with its blue background.
Asset type: Android adaptive icon foreground bitmap with an opaque full-bleed blue background.
Make exactly one adjustment: uniformly reduce only the white-and-mint PG monogram to 74% of its current width and height, keeping it centered in the original square canvas. The final PG mark must be no wider than 49% of the full canvas and about 30% high. These exact generous margins are needed for Android adaptive launcher masking.
Preserve the PG letter geometry, original white and mint colors, clean curves, original proportions, and original smooth blue background gradient. Extend the existing gradient smoothly through the space freed by the smaller monogram, with no patches, seams, boxes, noise or speckles.
Keep the final image opaque: a perfect full-bleed blue square extending to all four corners. No transparency, no outer rounded-square container, no border, no shadow, no other text or decoration. Deliver one single clean production-ready icon.
```

