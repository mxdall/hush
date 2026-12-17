# Fonts for the native apps

Satoshi and Space Grotesk as TTF, for Android and iOS, which cannot use the
woff2 the web build serves. The web's own font loading is untouched: the web
app keeps its woff2 files in `hush-app/fonts/`.

| file | family | weight | use |
| --- | --- | --- | --- |
| `satoshi_light.ttf` | Satoshi | 300 | rare, small labels |
| `satoshi_regular.ttf` | Satoshi | 400 | everything you read: messages, rows, body |
| `satoshi_medium.ttf` | Satoshi | 500 | names, emphasised row text |
| `satoshi_bold.ttf` | Satoshi | 700 | strong emphasis |
| `space_grotesk_regular.ttf` | Space Grotesk | 400 | titles and numerals |
| `space_grotesk_medium.ttf` | Space Grotesk | 500 | titles at larger sizes |
| `space_grotesk_bold.ttf` | Space Grotesk | 700 | the wordmark and big numbers |

Names are lowercase with underscores so they can be dropped straight into an
Android `res/font/` directory (`R.font.satoshi_regular`) or an iOS bundle
without renaming.

Satoshi is the complete family file from Fontshare (506 glyphs, Latin plus
accents). Space Grotesk is instanced from the official variable font at 400,
500 and 700 (1001 glyphs, Latin plus punctuation), because Google ships it as
a variable font only.

Licences travel with them:

- `LICENSE-Satoshi-FFL.txt` - Fontshare Free Font Licence (FFL), the licence
  Satoshi is published under. Keep it with the fonts.
- `LICENSE-SpaceGrotesk-OFL.txt` - SIL Open Font License 1.1. Keep it with the
  fonts, and do not sell the fonts on their own.
