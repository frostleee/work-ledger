import Foundation

/// A planning estimate, not an invoice or payment record.
public struct ContractEstimate: Equatable, Sendable {
    public let baseAmount: Decimal
    public let unapprovedExtraSeconds: TimeInterval
    public let potentialExtraAmount: Decimal?
}

extension Project {
    /// Hourly projects estimate billable time at the negotiated rate.
    /// Fixed projects show the fixed fee and quote optional overtime separately.
    public func monthlyEstimate(billableSeconds: TimeInterval) -> ContractEstimate {
        let seconds = billableSeconds.isFinite ? max(0, billableSeconds) : 0
        switch kind {
        case .hourly:
            return ContractEstimate(
                baseAmount: rate * Decimal(seconds) / 3600,
                unapprovedExtraSeconds: 0,
                potentialExtraAmount: nil
            )
        case .fixed:
            let overtime = monthlyMinutes.map { max(0, seconds - Double($0) * 60) } ?? 0
            return ContractEstimate(
                baseAmount: rate,
                unapprovedExtraSeconds: overtime,
                potentialExtraAmount: overtime > 0 ? extraHourlyRate.map { $0 * Decimal(overtime) / 3600 } : nil
            )
        }
    }
}
