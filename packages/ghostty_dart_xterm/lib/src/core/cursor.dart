// Ported from package:xterm 4.0.0 (lib/src/core/cursor.dart).
// Copyright (c) 2020 xuty. MIT License, see LICENSE.xterm.
// Changed: has the underline colour and the attributes of xterm2 (ADR 0016).

import 'cell.dart';

/// The text style new text is written with (the SGR pen): colours as
/// [CellColor] values and [CellAttr] bits.
///
/// Not the cursor's shape.
class CursorStyle {
  /// The foreground colour, a [CellColor] value.
  int foreground;

  /// The background colour, a [CellColor] value.
  int background;

  /// The [CellAttr] bits.
  int attrs;

  /// The packed colour of the underline, or 0 for the text's.
  ///
  /// From xterm2.
  int underlineColor;

  /// Creates a style; all zero is the default style.
  CursorStyle({
    this.foreground = 0,
    this.background = 0,
    this.attrs = 0,
    this.underlineColor = 0,
  });

  /// A shared default style.
  ///
  /// Mutable, as in xterm: do not change it.
  static final empty = CursorStyle();

  /// Sets bold.
  void setBold() {
    attrs |= CellAttr.bold;
  }

  /// Sets faint.
  void setFaint() {
    attrs |= CellAttr.faint;
  }

  /// Sets italic.
  void setItalic() {
    attrs |= CellAttr.italic;
  }

  /// Sets underline.
  void setUnderline() {
    attrs = attrs & ~CellAttr.underlineMask | CellAttr.underline;
  }

  /// Sets blink.
  void setBlink() {
    attrs |= CellAttr.blink;
  }

  /// Sets inverse video.
  void setInverse() {
    attrs |= CellAttr.inverse;
  }

  /// Sets invisible.
  void setInvisible() {
    attrs |= CellAttr.invisible;
  }

  /// Sets strikethrough.
  void setStrikethrough() {
    attrs |= CellAttr.strikethrough;
  }

  /// Clears bold.
  void unsetBold() {
    attrs &= ~CellAttr.bold;
  }

  /// Clears faint.
  void unsetFaint() {
    attrs &= ~CellAttr.faint;
  }

  /// Clears italic.
  void unsetItalic() {
    attrs &= ~CellAttr.italic;
  }

  /// Clears underline.
  void unsetUnderline() {
    attrs &= ~CellAttr.underlineMask;
  }

  /// Clears blink.
  void unsetBlink() {
    attrs &= ~CellAttr.blink;
  }

  /// Clears inverse video.
  void unsetInverse() {
    attrs &= ~CellAttr.inverse;
  }

  /// Clears invisible.
  void unsetInvisible() {
    attrs &= ~CellAttr.invisible;
  }

  /// Clears strikethrough.
  void unsetStrikethrough() {
    attrs &= ~CellAttr.strikethrough;
  }

  /// Turns a double underline on.
  ///
  /// From xterm2.
  void setDoubleUnderline() {
    _setUnderline(CellAttr.doubleUnderline);
  }

  /// Turns a curly underline on.
  ///
  /// From xterm2.
  void setUndercurl() {
    _setUnderline(CellAttr.undercurl);
  }

  /// Turns a dotted underline on.
  ///
  /// From xterm2.
  void setDottedUnderline() {
    _setUnderline(CellAttr.dottedUnderline);
  }

  /// Turns a dashed underline on.
  ///
  /// From xterm2.
  void setDashedUnderline() {
    _setUnderline(CellAttr.dashedUnderline);
  }

  void _setUnderline(int kind) {
    attrs = attrs & ~CellAttr.underlineMask | CellAttr.underline | kind;
  }

  /// Turns overline on.
  ///
  /// From xterm2.
  void setOverline() {
    attrs |= CellAttr.overline;
  }

  /// Turns overline off.
  ///
  /// From xterm2.
  void unsetOverline() {
    attrs &= ~CellAttr.overline;
  }

  /// Protects the text from a selective erase.
  ///
  /// From xterm2.
  void setProtected() {
    attrs |= CellAttr.protected;
  }

  /// Stops protecting the text.
  ///
  /// From xterm2.
  void unsetProtected() {
    attrs &= ~CellAttr.protected;
  }

  /// Whether the underline is double.
  ///
  /// From xterm2.
  bool get isDoubleUnderline => (attrs & CellAttr.doubleUnderline) != 0;

  /// Whether the underline is curly.
  ///
  /// From xterm2.
  bool get isUndercurl => (attrs & CellAttr.undercurl) != 0;

  /// Whether the underline is dotted.
  ///
  /// From xterm2.
  bool get isDottedUnderline => (attrs & CellAttr.dottedUnderline) != 0;

  /// Whether the underline is dashed.
  ///
  /// From xterm2.
  bool get isDashedUnderline => (attrs & CellAttr.dashedUnderline) != 0;

  /// Whether overline is on.
  ///
  /// From xterm2.
  bool get isOverline => (attrs & CellAttr.overline) != 0;

  /// Whether the text is protected from a selective erase.
  ///
  /// From xterm2.
  bool get isProtected => (attrs & CellAttr.protected) != 0;

  /// Sets the colour of the underline to entry [color] of the palette.
  ///
  /// From xterm2.
  void setUnderlineColor256(int color) {
    underlineColor = color | CellColor.palette;
  }

  /// Sets the colour of the underline.
  ///
  /// From xterm2.
  void setUnderlineColorRgb(int r, int g, int b) {
    underlineColor = (r << 16) | (g << 8) | b | CellColor.rgb;
  }

  /// Gives the underline the colour of the text.
  ///
  /// From xterm2.
  void resetUnderlineColor() {
    underlineColor = 0;
  }

  /// Whether the style is bold.
  bool get isBold => (attrs & CellAttr.bold) != 0;

  /// Whether the style is faint.
  bool get isFaint => (attrs & CellAttr.faint) != 0;

  /// Whether the style is italic (sic: xterm's name).
  bool get isItalis => (attrs & CellAttr.italic) != 0;

  /// Whether the style is underlined.
  bool get isUnderline => (attrs & CellAttr.underline) != 0;

  /// Whether the style is blinking.
  bool get isBlink => (attrs & CellAttr.blink) != 0;

  /// Whether the style is inverse video.
  bool get isInverse => (attrs & CellAttr.inverse) != 0;

  /// Whether the style is invisible.
  bool get isInvisible => (attrs & CellAttr.invisible) != 0;

  /// Sets the foreground to named colour [color] (0–15).
  void setForegroundColor16(int color) {
    foreground = color | CellColor.named;
  }

  /// Sets the foreground to palette colour [color] (0–255).
  void setForegroundColor256(int color) {
    foreground = color | CellColor.palette;
  }

  /// Sets the foreground to the RGB colour [r], [g], [b].
  void setForegroundColorRgb(int r, int g, int b) {
    foreground = (r << 16) | (g << 8) | b | CellColor.rgb;
  }

  /// Resets the foreground to the default colour.
  void resetForegroundColor() {
    foreground = 0; // | CellColor.normal;
  }

  /// Sets the background to named colour [color] (0–15).
  void setBackgroundColor16(int color) {
    background = color | CellColor.named;
  }

  /// Sets the background to palette colour [color] (0–255).
  void setBackgroundColor256(int color) {
    background = color | CellColor.palette;
  }

  /// Sets the background to the RGB colour [r], [g], [b].
  void setBackgroundColorRgb(int r, int g, int b) {
    background = (r << 16) | (g << 8) | b | CellColor.rgb;
  }

  /// Resets the background to the default colour.
  void resetBackgroundColor() {
    background = 0; // | CellColor.normal;
  }

  /// Resets colours and attributes to the default.
  void reset() {
    foreground = 0;
    background = 0;
    attrs = 0;
    underlineColor = 0;
  }
}

/// A mutable cell position.
class CursorPosition {
  /// The column.
  int x;

  /// The row.
  int y;

  /// Creates a position at column [x], row [y].
  CursorPosition(this.x, this.y);
}
