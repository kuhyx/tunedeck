# TODO: untranslated title when oEmbed refuses — REMOVE ME AFTER FINISH

## what
`core/tunedeck_core/original_title.py` gets the untranslated title from
oEmbed. oEmbed answers 401 for videos whose uploader disabled embedding
(seen on the phone 2026-10-19: k5wQwvHdNBo), and the fallback is the
extractor's `videoDetails.title`, requested with `hl=en`
(`innertube.py`), which YouTube may have machine-translated.

## must
- find a second untranslated source for embedding-disabled videos and use it
  at play, download and in `retag`
- must not: add a per-row request to search/list results

## done
`title_original ok:false` events for embedding-disabled videos are followed
by a correct original title (pytest with a 401 fixture, then on the phone:
play k5wQwvHdNBo and compare now-playing with the uploader's title).
