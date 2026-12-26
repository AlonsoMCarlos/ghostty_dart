A terminal can be saved as bytes and brought back, with its screens, scrollback,
cursor, modes and images. That is how to move one to another process or isolate,
or to keep a tab without its terminal.

## Save and restore

<?code-excerpt "example/guides/state_and_memory.dart (save)"?>
```dart
final Uint8List snapshot = terminal.encodeSnapshot();
```

<?code-excerpt "example/guides/state_and_memory.dart (restore)"?>
```dart
final decoder = SnapshotDecoder(snapshot);
final terminal = decoder.decode(); // yours: dispose it when done
decoder.dispose();
```

A long scrollback takes a while. To show the screen first and restore the history
bit by bit:

<?code-excerpt "example/guides/state_and_memory.dart (restore-steps)"?>
```dart
final decoder = SnapshotDecoder(snapshot);
final terminal = decoder.ready(); // the screen, ready to draw
show(terminal);
while (decoder.next() != null) {
  await Future<void>.delayed(Duration.zero); // let the app draw
}
decoder.dispose();
```

Two limits to know about:

- **Do not keep snapshots across upgrades.** Their format can change with any
  version of libghostty-vt, and another version may reject them.
- **An unfinished sequence** cannot be saved unless `continuationMaxBytes` was set
  before it was written. Without that, save when `isVtGround` is `true`.

The callbacks of the terminal are not part of a snapshot; set them again.

## Use less memory

`scrollbackMaxBytes` and `scrollbackMaxLines` limit the history. On top of that,
`compress` packs what is no longer on screen, which is read as before. Each call
does a little work, so call it again while there is more:

<?code-excerpt "example/guides/state_and_memory.dart (compress)"?>
```dart
// Call it when nothing has been written for a while.
if (terminal.compress() == CompressionResult.pending) later();
```

`compressionActivity` changes when there is something new to compress.

To see what a terminal uses:

<?code-excerpt "example/guides/state_and_memory.dart (memory)"?>
```dart
final bytes = terminal.memoryUsage.primary.residentBytes;
print('${bytes ~/ 1024} KiB');
```
