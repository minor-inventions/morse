#if DEBUG
    import EventKit
    import Foundation

    /// What a right answer has to name, worked out from EventKit directly. Nothing is printed.
    extension CalendarLiveBenchmark {
        /// Every timed or all-day event that day, by its title or its start time.
        func lists(_ day: Date, _ answer: String) -> Bool {
            let lower = answer.lowercased()
            let events = events(on: day).prefix(10)
            if events.isEmpty {
                return ["nothing", "no events", "clear", "free", "don't have", "no meetings"].contains {
                    lower.contains($0)
                }
            }
            return events.allSatisfy { event in
                let title = (event.title ?? "").lowercased()
                return (!title.isEmpty && lower.contains(title))
                    || (!event.isAllDay && mentions(event.startDate, lower))
            }
        }

        /// Each free stretch of 15 minutes or more between 8:00 and 20:00, by its start time.
        func frees(_ day: Date, _ answer: String) -> Bool {
            let lower = answer.lowercased()
            guard var cursor = calendar.date(bySettingHour: 8, minute: 0, second: 0, of: day),
                let close = calendar.date(bySettingHour: 20, minute: 0, second: 0, of: day)
            else { return false }
            var starts: [Date] = []
            let busy = events(on: day).filter { !$0.isAllDay && $0.availability != .free }
            for event in busy where event.endDate > cursor {
                if event.startDate >= close { break }
                if event.startDate.timeIntervalSince(cursor) >= 15 * 60 { starts.append(cursor) }
                cursor = max(cursor, event.endDate)
            }
            if close.timeIntervalSince(cursor) >= 15 * 60 { starts.append(cursor) }
            if starts.count == 1, starts[0] == calendar.date(bySettingHour: 8, minute: 0, second: 0, of: day) {
                return lower.contains("all day") || lower.contains("whole day") || lower.contains("free")
                    || mentions(starts[0], lower)
            }
            return starts.allSatisfy { mentions($0, lower) }
        }

        func mentions(_ date: Date, _ lower: String) -> Bool {
            let hour = calendar.component(.hour, from: date)
            let minute = calendar.component(.minute, from: date)
            let twelve = hour % 12 == 0 ? 12 : hour % 12
            let mm = String(format: "%02d", minute)
            var forms = ["\(hour):\(mm)", String(format: "%02d:%@", hour, mm), "\(twelve):\(mm)"]
            if minute == 0 {
                forms += [
                    "\(twelve) am", "\(twelve)am", "\(twelve) pm", "\(twelve)pm", "\(twelve) a.m", "\(twelve) p.m",
                ]
                if hour == 12 { forms.append("noon") }
            }
            return forms.contains { lower.contains($0) }
        }

        func events(on day: Date) -> [EKEvent] {
            let end = calendar.date(byAdding: .day, value: 1, to: day) ?? day
            return ek.events(matching: ek.predicateForEvents(withStart: day, end: end, calendars: nil))
                .sorted { $0.startDate < $1.startDate }
        }

        func tests(on day: Date) -> [EKEvent] {
            events(on: day).filter { ($0.title ?? "").lowercased().hasPrefix(Self.marker) }
        }
    }
#endif
