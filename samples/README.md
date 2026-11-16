# Test videos

The test videos are public YouTube range sessions. They aren't in the repo (200 to 630 MB each, and they aren't ours to redistribute). Each one is fetched as the H.264 video-only stream, capped at 1920 px on both sides, which is the file every device run played.

| `video_id` | YouTube ID | Size of the file the devices played | What it is |
|---|---|---|---|
| `lefty16` | `M4uSoyRvSKg` | 200,293,496 bytes | Left-handed golfer, 16.7 min |
| `johnnydtl29` | `GkmKZveFD8M` | 631,934,439 bytes | Down the line, portrait, 60 fps, 29 min |
| `johnnyfo29` | `U1yf9pn80Zo` | 419,000,627 bytes | Same golfer, also down the line, portrait, 30 fps, 29 min |
| `ye40` | `vfRcFU3u5o0` | 510,737,893 bytes | Face-on, portrait, indoor bay, 40 min |
| `adam22` | `UJ1gZ2tkZhc` | 241,009,786 bytes | Backlit silhouette, 60 fps, 22 min |

The last four are held-out videos: no setting or model was fitted on them.

## Fetching them

`tools/run_android.py` downloads any that are missing into `data/sessions/<video_id>/video.mp4` before a run, and says so if the size differs from the table. To fetch one by hand into this folder under the name the manifests use:

```bash
python -m yt_dlp -f "bestvideo[vcodec^=avc1][height<=1920][width<=1920]" -o samples/ye40.mp4 "https://www.youtube.com/watch?v=vfRcFU3u5o0"
```

YouTube may re-encode a video, so a later download can differ in size from the table. That is why `source_video.sha256` is null in the manifests.
