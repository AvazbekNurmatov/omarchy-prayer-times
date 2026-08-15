# Prayer Times — an Omarchy 4 bar widget

The next prayer and a live countdown in the bar; the whole day in a popup.
Computes locally, so it keeps working with no network. Uzbekistan is served by
**islom.uz**'s own calculation, verified to the minute.

```
☾ Asr 17:20        further out — name and clock time
☾ Asr 12m          inside the last 15 minutes, in the bar's urgent colour
```

Left click opens the day. Right click refreshes. Middle click opens the source.

![The popup](preview.png)

## Install

```bash
omarchy plugin add https://github.com/AvazbekNurmatov/omarchy-prayer-times.git --enable
omarchy bar move nurmatov.prayer-times --section right --index 0
```

Needs Python 3 (in the base install) and nothing else — no packages, no `jq`.

Uninstall with `omarchy plugin remove nurmatov.prayer-times`.

## Why this one

Prayer times are not an astronomy problem. The sun maths is settled — this
engine and the Aladhan API agree within a minute or two anywhere on earth.
Every real disagreement comes from **convention**: the twilight angle used for
Fajr and Isha, whether Asr falls at shadow ×1 (Shafi) or ×2 (Hanafi), and any
local adjustment the country's authority applies.

Get the convention wrong and Asr can be an hour out. So this widget's whole
job is picking the right convention for where you are, and being honest about
how sure it is.

- **Per-country defaults** — 31 countries mapped to their authority's method
  and asr rule, across 24 calculation methods. Hanafi asr is the default in
  Uzbekistan, Pakistan, India, Bangladesh, Afghanistan, Kazakhstan, Kyrgyzstan,
  Tajikistan, Turkmenistan and Russia.
- **Asr rule is one click** in the popup, because it is the setting most worth
  changing and the one that moves times the most.
- **Honest provenance.** The popup states whether the convention in use has
  been checked against the authority or is only a sensible default.
- **Works offline.** Coordinates are cached; the astronomy runs locally.

## Where the numbers come from

islom.uz has **no prayer-times endpoint**. Its `/taqvim` page publishes city
coordinates from `new.islom.uz/api/v1/regions` and then does the astronomy in
the browser with [adhan](https://github.com/batoulapps/adhan-js), configured
as: `Other` method, Fajr and Isha both **15.5°**, **Hanafi** asr, Shom shown
**four minutes** after sunset, Ishroq twenty minutes after sunrise, Tahajjud
two thirds through the night.

This reproduces that calculation, so Uzbek users see the same numbers
islom.uz shows — offline, and for any of the 91 cities it publishes. Checked
against a headless render of https://islom.uz/taqvim for Toshkent on
2026-08-15; all eight times identical:

| | Bomdod | Quyosh | Ishroq | Peshin | Asr | Shom | Xufton | Tahajjud |
|---|---|---|---|---|---|---|---|---|
| islom.uz | 04:04 | 05:32 | 05:52 | 12:28 | 17:20 | 19:27 | 20:50 | 01:11 |
| this widget | 04:04 | 05:32 | 05:52 | 12:28 | 17:20 | 19:27 | 20:50 | 01:11 |

### Fallbacks

| | primary | fallback | last resort |
|---|---|---|---|
| Uzbek city | islom.uz coordinates + islom.uz's calculation | scrape `namozvaqti.uz` | that city's cache, marked stale |
| anywhere else | Open-Meteo coordinates + the country's method | `api.aladhan.com` | same |

Nothing is ever invented: with no source and no cache, the pill stays empty and
the popup says so. Note namozvaqti.uz is a *different* source, not a mirror —
it differs from islom.uz by a few minutes on Peshin, Shom and Xufton.

## Location

Left empty (the default) the widget works it out: Omarchy's weather-widget
location if you have set one, otherwise your IP. **IP detection is often
wrong** — it can be hundreds of kilometres out — so the popup always says
which source it used, and clicking the city name opens a search to fix it.
Choosing a city writes this widget's own `city` setting and does *not* move
your weather widget.

## Accuracy, and how far it is actually checked

Every country mapping carries how far the claim has been tested:

| flag | meaning |
|---|---|
| `authority` | compared against the authority's own published table |
| `default` | the conventional pairing — believed right, **not** verified |
| `fallback` | no mapping; Muslim World League with a standard asr |
| `user` | you set it yourself |

**Only Uzbekistan is `authority` today.** The other 30 countries are informed
defaults. This is deliberately not marketed as globally verified, because it
is not.

```bash
bin/verify-prayer-times --tier a     # engine check, all countries
bin/verify-prayer-times --tier b     # authority check (needs chromium)
bin/verify-prayer-times --country PK
```

**Tier A** computes locally, then asks Aladhan for the same place with the
*same* method and school. Agreement proves the astronomy and the method
parameters. It proves nothing about whether that method is the one the country
actually uses — both sides were told which convention to apply.

**Tier B** compares against the authority's own published table and is the only
tier that can promote an entry to `authority`. It needs a per-country adapter;
`islom.uz/taqvim` is the one that exists.

Last run (2026-08-15): Tier B **exact** for Uzbekistan; Tier A within 3 minutes
for 28 of 31 countries. Three known outliers, deliberately not "fixed" by
copying Aladhan: Kazan's Fajr (high-latitude rule at 55.8°N), and Casablanca
and Lisbon's Dhuhr (offsets Aladhan applies but does not document, so matching
them would be guesswork). Adding Tier B adapters for the largest populations —
Diyanet, Kemenag, JAKIM, Umm al-Qura — is the roadmap.

## Settings

On the widget's entry in `~/.config/omarchy/shell.json`:

```json
{ "id": "nurmatov.prayer-times", "city": "Istanbul", "madhab": "hanafi", "timeFormat": "12" }
```

| key | default | meaning |
|---|---|---|
| `city` | *(empty)* | empty auto-detects; any city worldwide |
| `method` | `auto` | by country; see `bin/omarchy-prayer-times --list-methods` |
| `madhab` | `auto` | `shafi` (shadow ×1) or `hanafi` (×2) |
| `names` | `auto` | `uz` for Uzbek cities, else `en`; `ar` available |
| `timeFormat` | `auto` | `12` or `24` |
| `display` | `next` | `next`, `countdown`, `both`, `time` |
| `icon` | `` | glyph before the label; empty for none |
| `urgentMinutes` | `15` | when the pill turns urgent and switches to a countdown |
| `refreshMinutes` | `30` | how often the backend re-runs |

## The backend on its own

```bash
bin/omarchy-prayer-times --pretty
bin/omarchy-prayer-times --city Cairo --method egyptian
bin/omarchy-prayer-times --check          # every source, side by side
bin/omarchy-prayer-times --offline
```

## Tests

```bash
node bin/test-model.js        # countdown, pill, popup-row and formatting logic
bin/verify-prayer-times       # drift against independent references
```

## Notes

- High latitudes use adhan's middle-of-the-night rule, so Fajr and Isha stay
  inside the night where the twilight angles are never reached. Polar day has
  no meaningful answer from any method; the local calculation declines and the
  remote fallback takes over.
- Times are shown in the **city's** timezone, not the machine's.
- Sunrise is listed but never counted down to — it ends Fajr's window rather
  than being a prayer.
- The Hijri date comes from Aladhan, cached daily, with an arithmetical
  fallback offline that is marked "approx" since it can differ by a day.

## Credit

[husamemadH/omarchy-quattro-prayer-times](https://github.com/husamemadH/omarchy-quattro-prayer-times)
got there first and is worth a look if you want something smaller and simpler.
Reading it is what prompted two decisions here: reusing Omarchy's own
weather-widget location for auto-detection, and listing Sunrise without
counting down to it.

MIT licensed.
