# Sourced by build.sh. Isolate the two 16.0 declarations from the normal
# SDK module cache and from the separate SwiftUI conformance compilation.
for module in Foundation AppIntents; do
  mkdir -p "$B/floor/$module.swiftmodule"
  cp "shim/floor/$module.swiftinterface" "$B/floor/$module.swiftmodule/$TRIPLE.swiftinterface"
done
"${SW[@]}" -module-name GPTCompat16Conf -enable-library-evolution -I "$B/floor" \
  -module-cache-path "$B/floor-cache" -c shim/floor/Conformances.swift -o "$B/floor_conf.o"
COBJS+=("$B/floor_conf.o")
