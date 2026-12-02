# Basalt LLM Widget (Plasma 6)

<p align="center">
  <a href="package/contents/images/icon.svg">
    <img src="package/contents/images/icon.svg" alt="Basalt LLM Widget icon" width="120">
  </a>
</p>

A Plasma 6 widget that toggles a local [Basalt](https://github.com/jesdga95/basalt)
LLM Inference Engine.

I got tired of using CLI to start and stop Basalt on my gaming PC so I slopped this together.

What it does:
- toggle the Basalt server on/off, with an indicator dot (green = serving),
- show the model currently served,
- show live prefill / decode throughput in tokens/s.

## Quick start

```sh
./install.sh                                  # build + install plugin + plasmoid
systemctl --user restart plasma-plasmashell.service
```

Then add the widget via *Add Widgets… → Basalt LLM Widget*.

Stopping the server terminates model serving — only do it when you mean it.
The widget only polls `/metrics` read-only every 2 s.

## Configuration

Right-click the widget → *Configure*. Set the **install path** (the Basalt
directory containing the run scripts) and pick a `run-*.sh` script from the
drop-down. Port defaults to `8080`. See [Configuration](docs/configuration.md).

## Documentation

- [Architecture](docs/architecture.md) — components, QML and C++ module notes
- [Build and install](docs/build-install.md) — requirements, install layout, plasmashell restart
- [Tests and lint](docs/testing.md) — test scripts and qmllint
- [Configuration](docs/configuration.md) — widget settings

More background: [plans/](plans/) (milestone history and design notes).
