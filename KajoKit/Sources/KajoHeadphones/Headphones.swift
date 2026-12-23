public struct Headphones: Hashable, Sendable {
    /// Stays the same each time they connect.
    public let id: String
    public let name: String

    /// Apple's number for the model, or nil for headphones from others.
    public let appleModel: Int?

    public init(id: String, name: String, appleModel: Int?) {
        self.id = id
        self.name = name
        self.appleModel = appleModel
    }

    /// Reads what the audio system says. It adds the direction to the identifier,
    /// and gives the model as two hexadecimal numbers, the maker's last.
    public init(audioID: String, name: String, audioModel: String) {
        let numbers = audioModel.split(separator: " ").map { Int($0, radix: 16) }
        self.init(id: audioID.split(separator: ":").first.map(String.init) ?? audioID, name: name,
                  appleModel: numbers.count == 2 && numbers[1] == 0x4C ? numbers[0] : nil)
    }

    public var symbolName: String {
        switch appleModel {
        case 0x2002, 0x200F: "airpods"
        case 0x2013: "airpods.gen3"
        case 0x2019, 0x201B: "airpods.gen4"
        case 0x200E, 0x2014, 0x2024, 0x2027: "airpods.pro"
        case 0x200A, 0x201F: "airpods.max"
        default: "headphones"
        }
    }

    /// Finds their charge among everything macOS knows the charge of, in percent.
    /// Of two earbuds the lower one counts, since it runs out first.
    public func charge(in accessories: [[String: Any]]) -> Int? {
        let headsets = accessories.filter { $0["Accessory Category"] as? String == "Headset" }
        // Names are what tells two of the same model apart, but can be out of date.
        let named = headsets.filter { $0["Name"] as? String == name }
        let sameModel = headsets.filter { appleModel != nil && $0["Product ID"] as? Int == appleModel }
        return (named.isEmpty ? sameModel : named)
            .flatMap { $0["Combined Parts"] as? [[String: Any]] ?? [$0] }
            .compactMap(Self.percent).min()
    }

    private static func percent(_ source: [String: Any]) -> Int? {
        guard let current = source["Current Capacity"] as? Int, let max = source["Max Capacity"] as? Int, max > 0
        else { return nil }
        return Int((Double(current) / Double(max) * 100).rounded())
    }
}
