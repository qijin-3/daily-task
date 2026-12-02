import Foundation

/// 极小的断言工具。
///
/// 本机只有 Command Line Tools，没有 XCTest（也没有 Xcode），所以这里自备一个校验程序：
/// `swift run DailyTaskChecks`。断言失败会打印位置并以非 0 退出，和单测一样能当门槛用。
enum Checks {
    static var passed = 0
    static var failures: [String] = []
    static var current = ""

    static func group(_ name: String) {
        current = name
    }

    static func record(_ message: String, file: String, line: Int) {
        failures.append("[\(current)] \(message)  —  \(file):\(line)")
    }
}

struct CheckFailure: Error {
    let message: String
}

func expect(
    _ condition: Bool,
    _ message: String = "断言不成立",
    file: String = #fileID,
    line: Int = #line
) {
    if condition {
        Checks.passed += 1
    } else {
        Checks.record(message, file: file, line: line)
    }
}

func expectEqual<T: Equatable>(
    _ lhs: T,
    _ rhs: T,
    _ message: String = "",
    file: String = #fileID,
    line: Int = #line
) {
    let text = message.isEmpty ? "" : "（\(message)）"
    expect(lhs == rhs, "期望 \(rhs)，实际 \(lhs)\(text)", file: file, line: line)
}

func expectFalse(
    _ condition: Bool,
    _ message: String,
    file: String = #fileID,
    line: Int = #line
) {
    expect(!condition, message, file: file, line: line)
}

func expectNil<T>(
    _ value: T?,
    _ message: String,
    file: String = #fileID,
    line: Int = #line
) {
    expect(value == nil, "\(message)，实际是 \(String(describing: value))", file: file, line: line)
}

func expectNotNil<T>(
    _ value: T?,
    _ message: String,
    file: String = #fileID,
    line: Int = #line
) {
    expect(value != nil, "\(message)，实际是 nil", file: file, line: line)
}

func require<T>(
    _ value: T?,
    _ message: String = "这个值不该是 nil",
    file: String = #fileID,
    line: Int = #line
) throws -> T {
    guard let value else {
        Checks.record(message, file: file, line: line)
        throw CheckFailure(message: message)
    }
    Checks.passed += 1
    return value
}

func runGroup(_ name: String, _ body: () throws -> Void) {
    Checks.group(name)
    do {
        try body()
    } catch let failure as CheckFailure {
        // 失败已经记下来了，后面的断言不再继续。
        _ = failure.message
    } catch {
        Checks.record("抛出非预期错误：\(error)", file: #fileID, line: #line)
    }
}
