# rivertags

## What it does

Reads river compositor state. Shows active tags. Nothing else. Just "werks".

## Usage

```bash
# run it
rivertags

# or in case you want to run rivertags continously
rivertags -l

# basic keybind example
riverctl map normal Super+Shift T spawn 'notify-send -t 2000 "Tags" "$(rivertags)"'
```

## Build

```bash
zig build
```

Binary goes to `zig-out/bin/rivertags`.

## Why

Need to see active tags in river. Other tools are complex. This one just works. No config. No features. Just shows tags.

