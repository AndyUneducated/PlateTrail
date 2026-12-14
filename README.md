# PlateTrail

An iPhone app that reads licence plates from the live camera while you drive and keeps them as a per-trip log, entirely on device.

**Status: early development (M0, feasibility).** Nothing here is usable yet.

- iOS 27, iPhone only. No third-party dependencies, no accounts, no servers.
- A plate is only recorded when its text sits inside a plate-shaped region and several frames agree. Missing a plate is preferred over recording a wrong one.
- Design: [docs/superpowers/specs/2026-12-14-platetrail-design.md](docs/superpowers/specs/2026-12-14-platetrail-design.md) (Chinese).

## Layout

| Target | Role |
|---|---|
| `RecognitionPipeline` | Generic real-time recognition pipeline. Knows nothing about plates. |
| `PlateKit` | The plate profile: region detection, text reading, US plate rules. |
| `PlateStore` | Trips and sightings storage, import and export. |
| `plate-bench` | macOS command-line tool that scores the pipeline against annotated video. |

## Development

```bash
swift test
```

Real footage and annotations of real plates are never committed. See `TestData/manifest.json` for sources.

## License

MIT
