import Foundation

public enum SafeArithmetic {
    public static func add(_ a: Int64, _ b: Int64) -> Int64 {
        let (value, overflow) = a.addingReportingOverflow(b)
        return overflow ? (b >= 0 ? .max : .min) : value
    }
    public static func multiply(_ a: Int64, _ b: Int64) -> Int64 {
        let (value, overflow) = a.multipliedReportingOverflow(by: b)
        return overflow ? ((a >= 0) == (b >= 0) ? .max : .min) : value
    }
    public static func nonnegativeInteger(_ value: Double) -> Int64 {
        guard value.isFinite else { return value > 0 ? .max : 0 }
        guard value > 0 else { return 0 }
        if value >= Double(Int64.max) { return .max }
        return Int64(value)
    }
}
