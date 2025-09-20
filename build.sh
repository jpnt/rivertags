# generate the smallest possible static binary
rm -rf rivertags \
	&& zig build -Doptimize=ReleaseSmall \
	&& strip --strip-unneeded ./zig-out/bin/rivertags \
	&& mv ./zig-out/bin/rivertags rivertags \
	&& rm -rf ./zig-out
