import Foundation

/// Units for `5 km in miles`, `72 f to c`. Every unit is a factor to its dimension's base unit
/// (temperature is handled with offsets). Hand-written so it has no Foundation `Measurement` surprises.
enum UnitTable {
    enum Dimension { case length, mass, volume, speed, temperature, data, time }

    struct Unit {
        let symbol: String        // shown after the number: "mi", "kg", "°F"
        let dimension: Dimension
        let factor: Double        // to the base unit (m, kg, L, m/s, B, s); unused for temperature
    }

    private static func add(_ table: inout [String: Unit], _ names: [String], _ symbol: String, _ d: Dimension, _ factor: Double) {
        let unit = Unit(symbol: symbol, dimension: d, factor: factor)
        for name in names { table[name] = unit }
    }

    static let units: [String: Unit] = {
        var t: [String: Unit] = [:]
        // length (m)
        add(&t, ["mm", "millimeter", "millimeters", "millimetre", "millimetres"], "mm", .length, 0.001)
        add(&t, ["cm", "centimeter", "centimeters", "centimetre", "centimetres"], "cm", .length, 0.01)
        add(&t, ["m", "meter", "meters", "metre", "metres"], "m", .length, 1)
        add(&t, ["km", "kilometer", "kilometers", "kilometre", "kilometres"], "km", .length, 1000)
        add(&t, ["in", "inch", "inches"], "in", .length, 0.0254)
        add(&t, ["ft", "foot", "feet"], "ft", .length, 0.3048)
        add(&t, ["yd", "yard", "yards"], "yd", .length, 0.9144)
        add(&t, ["mi", "mile", "miles"], "mi", .length, 1609.344)
        // mass (kg)
        add(&t, ["mg", "milligram", "milligrams"], "mg", .mass, 1e-6)
        add(&t, ["g", "gram", "grams"], "g", .mass, 0.001)
        add(&t, ["kg", "kilo", "kilos", "kilogram", "kilograms"], "kg", .mass, 1)
        add(&t, ["oz", "ounce", "ounces"], "oz", .mass, 0.028349523125)
        add(&t, ["lb", "lbs", "pound", "pounds"], "lb", .mass, 0.45359237)
        add(&t, ["st", "stone"], "st", .mass, 6.35029318)
        // volume (L)
        add(&t, ["ml", "milliliter", "milliliters", "millilitre", "millilitres"], "mL", .volume, 0.001)
        add(&t, ["l", "liter", "liters", "litre", "litres"], "L", .volume, 1)
        add(&t, ["tsp", "teaspoon", "teaspoons"], "tsp", .volume, 0.00492892159375)
        add(&t, ["tbsp", "tablespoon", "tablespoons"], "tbsp", .volume, 0.01478676478125)
        add(&t, ["cup", "cups"], "cup", .volume, 0.2365882365)
        add(&t, ["pt", "pint", "pints"], "pt", .volume, 0.473176473)
        add(&t, ["qt", "quart", "quarts"], "qt", .volume, 0.946352946)
        add(&t, ["gal", "gallon", "gallons"], "gal", .volume, 3.785411784)
        // speed (m/s)
        add(&t, ["m/s", "mps"], "m/s", .speed, 1)
        add(&t, ["kph", "kmh", "km/h", "kmph"], "km/h", .speed, 1000.0 / 3600)
        add(&t, ["mph"], "mph", .speed, 1609.344 / 3600)
        add(&t, ["knot", "knots", "kn", "kt"], "kn", .speed, 1852.0 / 3600)
        // temperature
        add(&t, ["c", "celsius"], "°C", .temperature, 1)
        add(&t, ["f", "fahrenheit"], "°F", .temperature, 1)
        add(&t, ["k", "kelvin"], "K", .temperature, 1)
        // data (B, decimal like macOS)
        add(&t, ["kb", "kilobyte", "kilobytes"], "KB", .data, 1e3)
        add(&t, ["mb", "megabyte", "megabytes"], "MB", .data, 1e6)
        add(&t, ["gb", "gigabyte", "gigabytes"], "GB", .data, 1e9)
        add(&t, ["tb", "terabyte", "terabytes"], "TB", .data, 1e12)
        add(&t, ["kib"], "KiB", .data, 1024)
        add(&t, ["mib"], "MiB", .data, 1_048_576)
        add(&t, ["gib"], "GiB", .data, 1_073_741_824)
        add(&t, ["tib"], "TiB", .data, 1_099_511_627_776)
        // time (s)
        add(&t, ["ns", "nanosecond", "nanoseconds"], "ns", .time, 1e-9)
        add(&t, ["us", "µs", "μs", "microsecond", "microseconds"], "µs", .time, 1e-6)
        add(&t, ["ms", "msec", "msecs", "millisecond", "milliseconds"], "ms", .time, 1e-3)
        add(&t, ["s", "sec", "secs", "second", "seconds"], "s", .time, 1)
        add(&t, ["min", "mins", "minute", "minutes"], "min", .time, 60)
        add(&t, ["h", "hr", "hrs", "hour", "hours"], "h", .time, 3600)
        add(&t, ["d", "day", "days"], "d", .time, 86_400)
        add(&t, ["wk", "wks", "week", "weeks"], "wk", .time, 604_800)
        return t
    }()

    /// With no target, `5 km` goes to the matching US unit (and back), since that is what you are probably after.
    static let defaultTarget: [String: String] = [
        "km": "mi", "m": "ft", "cm": "in", "mm": "in", "mi": "km", "ft": "m", "in": "cm", "yd": "m",
        "kg": "lb", "g": "oz", "lb": "kg", "oz": "g", "mg": "oz", "st": "kg",
        "l": "gal", "ml": "cup", "gal": "l", "qt": "l", "pt": "ml", "cup": "ml", "tbsp": "ml", "tsp": "ml",
        "mph": "kph", "kph": "mph", "kmh": "mph", "km/h": "mph", "m/s": "mph", "knot": "mph", "knots": "mph",
        "ns": "ms", "us": "ms", "µs": "ms", "μs": "ms", "ms": "s", "s": "min", "sec": "min", "secs": "min", "second": "min", "seconds": "min",
        "min": "s", "mins": "s", "h": "min", "hr": "min", "hrs": "min", "d": "h", "day": "h", "days": "h", "wk": "d", "wks": "d", "week": "d", "weeks": "d",
        "c": "f", "celsius": "f", "f": "c", "fahrenheit": "c", "k": "c", "kelvin": "c",
    ]

    static func convert(_ value: Double, from: Unit, to: Unit) -> Double? {
        guard from.dimension == to.dimension else { return nil }
        if from.dimension == .temperature {
            let celsius: Double
            switch from.symbol { case "°F": celsius = (value - 32) * 5 / 9; case "K": celsius = value - 273.15; default: celsius = value }
            switch to.symbol { case "°F": return celsius * 9 / 5 + 32; case "K": return celsius + 273.15; default: return celsius }
        }
        return value * from.factor / to.factor
    }
}
