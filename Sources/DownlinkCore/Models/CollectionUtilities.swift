public func stableUnique<Element, ID: Hashable>(
    _ elements: [Element],
    by identifier: (Element) -> ID
) -> [Element] {
    var seen = Set<ID>()
    return elements.filter { seen.insert(identifier($0)).inserted }
}
