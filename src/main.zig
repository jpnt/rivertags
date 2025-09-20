const std = @import("std");

const wl = @import("wayland").client.wl;
const zriver = @import("wayland").client.zriver;

// River workspace tag state (1-9)
const Tag = struct {
    label: u8, // '1' to '9'
    focused: bool = false,  // currently focused workspace
    occupied: bool = false, // has windows
    urgent: bool = false,   // has urgent windows
};

const RiverTags = struct {
    // Wayland connection
    display: *wl.Display,
    registry: *wl.Registry,

    // River protocol objects
    status_manager: ?*zriver.StatusManagerV1 = null,
    output: ?*wl.Output = null,
    output_status: ?*zriver.OutputStatusV1 = null,

    // State tracking
    tags: [9]Tag,
    listen_mode: bool = false,

    // Protocol event flags - need all 3 for complete state
    got_focused: bool = false,
    got_urgent: bool = false,
    got_view_tags: bool = false,

    pub fn init() !RiverTags {
        const display = try wl.Display.connect(null);
        const registry = try display.getRegistry();

        // Initialize tags 1-9
        var tags: [9]Tag = undefined;
        for (&tags, 0..) |*tag, i| {
            tag.* = Tag{ .label = '1' + @as(u8, @intCast(i)) };
        }

        return RiverTags{
            .display = display,
            .registry = registry,
            .tags = tags,
        };
    }

    pub fn deinit(self: *RiverTags) void {
        if (self.output_status) |status| status.destroy();
        if (self.status_manager) |manager| manager.destroy();
        if (self.output) |output| output.destroy();
        self.registry.destroy();
        self.display.disconnect();
    }

    pub fn setup(self: *RiverTags) !void {
        self.registry.setListener(*RiverTags, registryListener, self);
        _ = self.display.roundtrip();
    }

    fn hasInitialState(self: *RiverTags) bool {
        return self.got_focused and self.got_urgent and self.got_view_tags;
    }

    pub fn printStatus(self: *RiverTags) void {
        // Only print if we have all initial state
        if (!self.hasInitialState()) {
            return;
        }

        // Stack buffers for tag labels (no heap allocation)
        var focused_buf: [9]u8 = undefined;
        var occupied_buf: [9]u8 = undefined;
        var urgent_buf: [9]u8 = undefined;

        var focused_len: usize = 0;
        var occupied_len: usize = 0;
        var urgent_len: usize = 0;

        // Collect tag labels into separate buffers
        for (self.tags) |tag| {
            if (tag.focused) {
                focused_buf[focused_len] = tag.label;
                focused_len += 1;
            }
            if (tag.occupied) {
                occupied_buf[occupied_len] = tag.label;
                occupied_len += 1;
            }
            if (tag.urgent) {
                urgent_buf[urgent_len] = tag.label;
                urgent_len += 1;
            }
        }

        const stdout = std.fs.File.stdout().deprecatedWriter();

        // Print only non-empty sections, space-separated
        var first = true;
        if (focused_len > 0) {
            stdout.print("focused:{s}", .{focused_buf[0..focused_len]}) catch {};
            first = false;
        }
        if (occupied_len > 0) {
            if (!first) stdout.print(" ", .{}) catch {};
            stdout.print("occupied:{s}", .{occupied_buf[0..occupied_len]}) catch {};
            first = false;
        }
        if (urgent_len > 0) {
            if (!first) stdout.print(" ", .{}) catch {};
            stdout.print("urgent:{s}", .{urgent_buf[0..urgent_len]}) catch {};
        }
        stdout.print("\n", .{}) catch {};

        // Flush stdout to ensure output is written immediately
        std.fs.File.stdout().sync() catch {};
    }

    fn registryListener(registry: *wl.Registry, event: wl.Registry.Event, self: *RiverTags) void {
        switch (event) {
            .global => |g| {
                self.bindGlobal(registry, g.name, g.interface) catch {};
            },
            .global_remove => {},
        }
    }

    fn bindGlobal(self: *RiverTags, registry: *wl.Registry, name: u32, iface: [*:0]const u8) !void {
        // Manual string comparison (avoid std.mem.eql bloat)
        const status_name = zriver.StatusManagerV1.interface.name;
        const output_name = wl.Output.interface.name;

        // Check for river status manager
        var i: usize = 0;
        while (iface[i] != 0 and status_name[i] != 0 and iface[i] == status_name[i]) i += 1;
        if (iface[i] == 0 and status_name[i] == 0) {
            self.status_manager = try registry.bind(name, zriver.StatusManagerV1, 2);
            return;
        }

        // Check for output (monitor) - only bind first one
        i = 0;
        while (iface[i] != 0 and output_name[i] != 0 and iface[i] == output_name[i]) i += 1;
        if (iface[i] == 0 and output_name[i] == 0 and self.output == null) {
            self.output = try registry.bind(name, wl.Output, 4);

            // Start listening to River status events
            if (self.status_manager) |manager| {
                self.output_status = try manager.getRiverOutputStatus(self.output.?);
                self.output_status.?.setListener(*RiverTags, outputStatusListener, self);
            }
        }
    }

    fn outputStatusListener(
        _: *zriver.OutputStatusV1,
        event: zriver.OutputStatusV1.Event,
        self: *RiverTags,
    ) void {
        switch (event) {
            .focused_tags => |data| {
                // River sends bitmask of focused tags
                for (&self.tags, 0..) |*tag, i| {
                    const mask = @as(u32, 1) << @as(u5, @intCast(i));
                    tag.focused = data.tags & mask != 0;
                }
                self.got_focused = true;
                self.printStatus();
            },
            .urgent_tags => |data| {
                // River sends bitmask of urgent tags
                for (&self.tags, 0..) |*tag, i| {
                    const mask = @as(u32, 1) << @as(u5, @intCast(i));
                    tag.urgent = data.tags & mask != 0;
                }
                self.got_urgent = true;
                self.printStatus();
            },
            .view_tags => |data| {
                // River sends array of occupied tag bitmasks (one per window)
                for (&self.tags) |*tag| {
                    tag.occupied = false;
                }
                for (data.tags.slice(u32)) |view| {
                    for (&self.tags, 0..) |*tag, i| {
                        const mask = @as(u32, 1) << @as(u5, @intCast(i));
                        if (view & mask != 0) tag.occupied = true;
                    }
                }
                self.got_view_tags = true;
                self.printStatus();
            },
        }
    }
};

fn printUsage() void {
    std.debug.print("Usage: rivertags [OPTIONS]\n", .{});
    std.debug.print("Options:\n", .{});
    std.debug.print("  -l, --listen    Listen continuously for tag changes\n", .{});
    std.debug.print("  -h, --help      Show this help message\n", .{});
}

pub fn main() !void {
    var listen_mode = false;

    // Simple arg parsing without heap allocation
    var arg_iter = std.process.args();
    _ = arg_iter.skip(); // skip program name

    while (arg_iter.next()) |arg| {
        if (arg[0] == '-') {
            if (arg[1] == 'l' or (arg[1] == '-' and arg[2] == 'l')) {
                listen_mode = true;
            } else if (arg[1] == 'h' or (arg[1] == '-' and arg[2] == 'h')) {
                printUsage();
                return;
            } else {
                std.debug.print("bad arg\n", .{});
                return;
            }
        }
    }

    var river_tags = try RiverTags.init();
    defer river_tags.deinit();

    river_tags.listen_mode = listen_mode;

    try river_tags.setup();

    if (listen_mode) {
        // Continuous mode: keep listening for tag changes
        while (true) {
            _ = river_tags.display.dispatch();
        }
    } else {
        // Run-once mode: get current state and exit
        var max_attempts: u32 = 10;
        while (!river_tags.hasInitialState() and max_attempts > 0) {
            _ = river_tags.display.roundtrip();
            max_attempts -= 1;
        }
        // Force flush and exit cleanly
        std.fs.File.stdout().sync() catch {};
    }
}
