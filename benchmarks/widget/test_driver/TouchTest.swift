// The tests of `mise run test:ios` (tool/test_ios.sh), as touch_test.dart is
// those of Android: XCUITest delivers the touches through the system, and iOS
// opens its own keyboard and rotates the screen. Each test starts the app.
import XCTest

/// What touch_app.dart reports; lengths in points.
private struct AppState: Decodable {
  let library: String
  let width, height, keyboard: Double
  let cols, rows, offset: Int
  let atBottom: Bool
  let cell: [Double]
  let selected: String?
  let handles: [[Double]]
  let typed: String
  /// When each piece of `typed` arrived, in milliseconds.
  let typedAt: [Int]
  /// How far down the last finger went.
  let finger: Double
  /// How many times a finger left the terminal.
  let lifts: Int

  var cellWidth: Double { cell[2] - cell[0] }
  var cellHeight: Double { cell[3] - cell[1] }

  /// The centre of a cell of the viewport.
  func at(_ col: Int, _ row: Int) -> CGPoint {
    CGPoint(
      x: cell[0] + (Double(col) + 0.5) * cellWidth,
      y: cell[1] + (Double(row) + 0.5) * cellHeight)
  }
}

private struct Timeout: Error {}

final class TouchTest: XCTestCase {
  private let app = XCUIApplication()

  override func setUpWithError() throws {
    continueAfterFailure = false
    XCUIDevice.shared.orientation = .portrait
    app.launch()
    // Until the first layout the terminal is 80 x 24.
    _ = try until("the first layout") { $0.width > 0 && $0.rows > 24 }
  }

  override func tearDown() {
    let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    shot.name = name
    shot.lifetime = .keepAlways
    add(shot)
  }

  /// The state once `ready` holds, which it must within 20 seconds.
  private func until(_ what: String, _ ready: (AppState) -> Bool) throws -> AppState {
    let end = Date() + 20
    var last = "no answer"
    while Date() < end {
      if let json = try? Data(contentsOf: URL(string: "http://127.0.0.1:8317")!) {
        last = String(decoding: json, as: UTF8.self)
        let state = try JSONDecoder().decode(AppState.self, from: json)
        if ready(state) { return state }
      }
      usleep(100_000)
    }
    XCTFail("\(what): not within 20 s; \(last)")
    throw Timeout()
  }

  private func state() throws -> AppState { try until("an answer") { _ in true } }

  /// The state once the viewport and the keyboard have stood still for half a
  /// second.
  private func settled() throws -> AppState {
    var last = try state()
    while true {
      usleep(500_000)
      let now = try state()
      if now.offset == last.offset && now.keyboard == last.keyboard { return now }
      last = now
    }
  }

  private func on(_ point: CGPoint) -> XCUICoordinate {
    app.coordinate(withNormalizedOffset: .zero)
      .withOffset(CGVector(dx: point.x, dy: point.y))
  }

  /// The state after `gesture`, of which a busy simulator tells the app late.
  private func after(_ gesture: () -> Void) throws -> AppState {
    let before = try state().lifts
    gesture()
    _ = try until("the touch") { $0.lifts > before }
    return try settled()
  }

  /// Drags at a velocity in points per second, and rests for `rest` seconds
  /// before lifting the finger.
  private func drag(
    _ from: CGPoint, _ to: CGPoint, velocity: Double, rest: Double
  ) throws -> AppState {
    try after {
      on(from).press(
        forDuration: 0.05, thenDragTo: on(to),
        withVelocity: XCUIGestureVelocity(velocity), thenHoldForDuration: rest)
    }
  }

  func testTheTerminalFillsTheScreen() throws {
    let now = try settled()
    XCTAssertEqual(Double(now.cols) * now.cellWidth, now.width, accuracy: now.cellWidth)
    XCTAssertTrue(now.atBottom)
  }

  func testASlowDragMovesTheTextWithTheFinger() throws {
    let before = try settled()
    let rows = 6
    let after = try drag(before.at(5, 8), before.at(5, 8 + rows), velocity: 100, rest: 0.5)
    let moved = before.offset - after.offset
    // The touch slop takes up to a row.
    XCTAssertTrue((rows - 2...rows).contains(moved), "\(moved) rows")
  }

  func testAFlingGoesOnAfterTheFingerIsLifted() throws {
    // Rows beyond those of the finger. A busy simulator delivers the last
    // touches late, and for Flutter a finger that stood still for 40 ms did not
    // fling. press(forDuration:thenDragTo:) sends only two touches at this
    // speed, which have no velocity.
    var beyond: [Int] = []
    while beyond.count < 5 && !beyond.contains(where: { $0 > 5 }) {
      let before = try settled()
      let landed = try after { app.swipeDown(velocity: .fast) }
      beyond.append(before.offset - landed.offset - Int(landed.finger / landed.cellHeight))
    }
    XCTAssertGreaterThan(beyond.last!, 5, "\(beyond)")
  }

  func testHoldingBackspaceRepeatsIt() throws {
    on(try settled().at(10, 6)).tap()
    _ = try until("the keyboard") { $0.keyboard > 0 }
    _ = try settled()
    let delete = app.keyboards.keys["delete"]
    // The simulator can deliver the first key up to two seconds late, and
    // nothing repeats until then.
    delete.tap()
    _ = try until("Backspace") { $0.typed == "\u{7f}" }
    delete.press(forDuration: 2)
    let now = try settled()
    // iOS repeats it after 500 ms and then every 100 ms: 16 in two seconds.
    XCTAssertGreaterThan(now.typed.count, 5, "at \(now.typedAt) ms")
    XCTAssertEqual(Set(now.typed), ["\u{7f}"])
  }

  func testALongPressSelectsAWordAndItsHandleExtendsIt() throws {
    // Every line is `line<n> alpha beta gamma`, with three digits here.
    on(try settled().at(10, 6)).press(forDuration: 1.2)
    let word = try until("the word") { $0.selected != nil }
    XCTAssertEqual(word.selected, "alpha")
    XCTAssertEqual(word.handles.count, 2)

    let end = word.handles[1]
    let handle = CGPoint(x: (end[0] + end[2]) / 2, y: (end[1] + end[3]) / 2)
    let more = try drag(
      handle, CGPoint(x: handle.x + 5 * word.cellWidth, y: handle.y),
      velocity: 100, rest: 0.2)
    XCTAssertEqual(more.selected, "alpha beta")
  }

  func testATapOpensTheKeyboardAndWhatItTypesArrives() throws {
    let before = try settled()
    on(before.at(10, 6)).tap()
    _ = try until("the keyboard") { $0.keyboard > 0 }
    let open = try settled()
    XCTAssertLessThan(open.rows, before.rows)
    XCTAssertEqual(open.cols, before.cols)

    for key in ["h", "o", "l", "a"] { app.keyboards.keys[key].tap() }
    _ = try until("the text") { $0.typed == "hola" }
    app.keyboards.keys["delete"].tap()
    _ = try until("Backspace") { $0.typed == "hola\u{7f}" }
    app.keyboards.buttons["Return"].tap()
    _ = try until("Enter") { $0.typed == "hola\u{7f}\r" }
  }

  // It leaves its keyboard open for the next test, so by its name it runs after
  // the ones that type in English.
  func testTheJapaneseKeyboardComposes() throws {
    on(try settled().at(10, 6)).tap()
    _ = try until("the keyboard") { $0.keyboard > 0 }
    app.buttons["Next keyboard"].tap()
    for key in ["な", "た"] { app.keyboards.keys[key].tap() }
    let katakana = app.cells["ナタ"]
    XCTAssertTrue(katakana.waitForExistence(timeout: 20))
    XCTAssertEqual(try state().typed, "")
    katakana.tap()
    _ = try until("the word") { $0.typed == "ナタ" }
    app.keyboards.buttons["Return"].tap()
    _ = try until("Enter") { $0.typed == "ナタ\r" }
  }

  func testRotationAndTheBackgroundKeepTheTerminal() throws {
    let before = try settled()
    XCUIDevice.shared.orientation = .landscapeLeft
    let turned = try until("landscape") { $0.width > $0.height && $0.cols > before.cols }
    XCTAssertLessThan(turned.rows, before.rows)
    XCUIDevice.shared.orientation = .portrait
    _ = try until("portrait") { $0.cols == before.cols && $0.rows == before.rows }

    XCUIDevice.shared.press(.home)
    XCTAssertTrue(app.wait(for: .runningBackground, timeout: 20))
    app.activate()
    let back = try settled()
    let dragged = try drag(back.at(5, 5), back.at(5, 11), velocity: 500, rest: 0)
    XCTAssertLessThan(dragged.offset, back.offset)
  }
}
