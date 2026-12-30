//
//  Assignment.swift
//  PPS Receipt Printer
//
//  Phase 14 – Dispatch and Field Intelligence
//

import Foundation

/// The field-execution record for a Job.
///
/// A Job remains the business record. An Assignment owns operational execution:
/// scheduling constraints, technician ownership, crew participation, dispatch
/// state, field progress, notes, timestamps, and history.
struct Assignment: Identifiable, Codable, Hashable {
    var id: UUID
    var assignmentNumber: String

    /// Business record from which this assignment originated.
    var jobID: UUID
    var jobNumber: String

    /// Denormalized references retained for fast operational lookup.
    var customerNumber: String
    var siteID: UUID?

    var status: AssignmentStatus
    var priority: AssignmentPriority
    var creationSource: AssignmentCreationSource

    var scheduling: AssignmentScheduling
    var crew: AssignmentCrew
    var history: AssignmentHistory

    /// Dispatcher and technician notes that apply to execution of the work.
    var dispatchNotes: String
    var fieldNotes: String

    /// Manual board order within a technician's route/day.
    var routeSequence: Int?

    var createdDate: Date
    var updatedDate: Date

    var dispatchedDate: Date?
    var enRouteDate: Date?
    var onSiteDate: Date?
    var workCompletedDate: Date?
    var invoiceReadyDate: Date?
    var closedDate: Date?
    var cancelledDate: Date?

    var lifecycleStatus: RecordLifecycleStatus

    init(
        id: UUID = UUID(),
        assignmentNumber: String,
        jobID: UUID,
        jobNumber: String,
        customerNumber: String,
        siteID: UUID? = nil,
        status: AssignmentStatus = .scheduled,
        priority: AssignmentPriority = .normal,
        creationSource: AssignmentCreationSource = .jobConversion,
        scheduling: AssignmentScheduling,
        crew: AssignmentCrew = AssignmentCrew(),
        history: AssignmentHistory = AssignmentHistory(),
        dispatchNotes: String = "",
        fieldNotes: String = "",
        routeSequence: Int? = nil,
        createdDate: Date = Date(),
        updatedDate: Date = Date(),
        dispatchedDate: Date? = nil,
        enRouteDate: Date? = nil,
        onSiteDate: Date? = nil,
        workCompletedDate: Date? = nil,
        invoiceReadyDate: Date? = nil,
        closedDate: Date? = nil,
        cancelledDate: Date? = nil,
        lifecycleStatus: RecordLifecycleStatus = .active
    ) {
        self.id = id
        self.assignmentNumber = assignmentNumber
        self.jobID = jobID
        self.jobNumber = jobNumber
        self.customerNumber = customerNumber
        self.siteID = siteID
        self.status = status
        self.priority = priority
        self.creationSource = creationSource
        self.scheduling = scheduling
        self.crew = crew
        self.history = history
        self.dispatchNotes = dispatchNotes
        self.fieldNotes = fieldNotes
        self.routeSequence = routeSequence
        self.createdDate = createdDate
        self.updatedDate = updatedDate
        self.dispatchedDate = dispatchedDate
        self.enRouteDate = enRouteDate
        self.onSiteDate = onSiteDate
        self.workCompletedDate = workCompletedDate
        self.invoiceReadyDate = invoiceReadyDate
        self.closedDate = closedDate
        self.cancelledDate = cancelledDate
        self.lifecycleStatus = lifecycleStatus
    }

    var primaryTechnicianID: UUID? {
        crew.primaryTechnicianID
    }

    var supportingTechnicianIDs: [UUID] {
        crew.supportingTechnicianIDs
    }

    var isOperationallyActive: Bool {
        lifecycleStatus == .active && status.isActive
    }

    var isReadyForDispatch: Bool {
        lifecycleStatus == .active &&
        status == .scheduled &&
        scheduling.isValid &&
        crew.isValid
    }

    var validationIssues: [AssignmentValidationIssue] {
        var issues: [AssignmentValidationIssue] = []

        if assignmentNumber.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            issues.append(.missingAssignmentNumber)
        }

        if jobNumber.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            issues.append(.missingJobNumber)
        }

        if customerNumber.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            issues.append(.missingCustomerNumber)
        }

        if !scheduling.isValid {
            issues.append(.invalidScheduling)
        }

        if !crew.isValid {
            issues.append(.invalidCrew)
        }

        return issues
    }

    var isValid: Bool {
        validationIssues.isEmpty
    }
}

enum AssignmentValidationIssue: String, Codable, Hashable {
    case missingAssignmentNumber = "The assignment number is required."
    case missingJobNumber = "The related job number is required."
    case missingCustomerNumber = "The related customer number is required."
    case invalidScheduling = "The assignment scheduling constraints are incomplete or invalid."
    case invalidCrew = "The assignment crew is incomplete or invalid."
}

extension Assignment {
    /// Multiple devices can independently generate the same recurring visit.
    /// Keep every stored record, but plan and edit its newest copy only when
    /// the older row is an untouched placeholder for the same crew.
    static func forPlanning(_ records: [Assignment]) -> [Assignment] {
        let recurring = records.filter {
            $0.lifecycleStatus == .active && $0.creationSource == .recurringWork
        }
        let byJob = Dictionary(grouping: recurring, by: \.jobID)
        return records.filter { row in
            guard row.creationSource == .recurringWork, row.lifecycleStatus == .active,
                  row.status == .scheduled, row.history.events.count == 1,
                  row.history.events.first?.type == .created,
                  row.fieldNotes.isEmpty, row.dispatchNotes.isEmpty,
                  row.crew.members.allSatisfy({ $0.laborMinutes == 0 && $0.note.isEmpty }),
                  let siblings = byJob[row.jobID], siblings.count > 1 else { return true }
            return !siblings.contains { other in
                guard other.id != row.id, other.siteID == row.siteID,
                      other.customerNumber == row.customerNumber,
                      other.primaryTechnicianID == row.primaryTechnicianID,
                      Set(other.supportingTechnicianIDs) == Set(row.supportingTechnicianIDs),
                      other.createdDate > row.createdDate ||
                        (other.createdDate == row.createdDate && other.id.uuidString < row.id.uuidString)
                else { return false }
                return other.scheduling == row.scheduling ||
                    other.scheduling.isOccurrenceOverride == true ||
                    other.history.events.contains { $0.type == .schedulingUpdated }
            }
        }
    }
}
