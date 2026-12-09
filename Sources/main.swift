// streamdeck-reconnect: brings a Stream Deck back when the Elgato app loses it.
//
// The Elgato app opens the deck once when it starts, resumes after sleep or
// unlock, or sees the deck attach. If that one open fails it drops the deck and
// never tries again; only a new USB attach makes it retry. This agent notices a
// deck the app should hold but does not, and re-enumerates that one USB device,
// which gives the app the fresh attach it needs.
//
// Idle cost is zero: it sleeps until the app writes its log (the app logs every
// resume, attach and failure), then reads a few IOKit registry entries.
import CoreGraphics
import Darwin
import Foundation
import IOKit
import IOUSBHost

let elgatoVendor = 0x0fd9
let appExecutable = "/Elgato Stream Deck.app/Contents/MacOS/Stream Deck"
let appClientName = ", Stream Deck"  // IOUserClientCreator reads "pid <n>, Stream Deck"
let appLog = NSHomeDirectory() + "/Library/Logs/ElgatoStreamDeck/StreamDeck.log"

// Timing, from the app's log: a failed open fails within 0.2 s; a fresh attach
// waits about 5 s before the app opens the deck, and the open takes 10 ms.
let checkDelay = 3.0     // after the first log write of a burst
let confirmDelay = 8.0   // a deck must stay unheld this long, past the app's 5 s attach wait
// At most 3 resets per 10 minutes, so a deck the app cannot open for another
// reason is not reset over and over.
let resetLimit = 3
let resetWindow = 600.0

func log(_ message: String) {
    let stamp = ISO8601DateFormatter.string(from: Date(), timeZone: .current,
                                            formatOptions: [.withInternetDateTime])
    print("\(stamp) \(message)")
}

// MARK: - State read from the system

struct Deck {
    let service: io_service_t
    let entryID: UInt64
    let serial: String
}

func property(_ entry: io_registry_entry_t, _ key: String) -> Any? {
    IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
}

/// Stream Decks on USB. Other Elgato devices (cameras, microphones) are left alone.
func decks() -> [Deck] {
    var iter: io_iterator_t = 0
    guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOUSBHostDevice"), &iter) == KERN_SUCCESS
    else { return [] }
    defer { IOObjectRelease(iter) }
    var found: [Deck] = []
    while case let service = IOIteratorNext(iter), service != 0 {
        let name = property(service, "USB Product Name") as? String ?? ""
        if property(service, "idVendor") as? Int == elgatoVendor, name.contains("Stream Deck") {
            var id: UInt64 = 0
            IORegistryEntryGetRegistryEntryID(service, &id)
            found.append(Deck(service: service, entryID: id,
                              serial: property(service, "USB Serial Number") as? String ?? "?"))
        } else {
            IOObjectRelease(service)
        }
    }
    return found
}

func release(_ list: [Deck]) { list.forEach { IOObjectRelease($0.service) } }

/// The app holds a deck when it has an HID user client open under it.
func appHolds(_ deck: Deck) -> Bool {
    var iter: io_iterator_t = 0
    guard IORegistryEntryCreateIterator(deck.service, kIOServicePlane,
                                        IOOptionBits(kIORegistryIterateRecursively), &iter) == KERN_SUCCESS
    else { return false }
    defer { IOObjectRelease(iter) }
    while case let entry = IOIteratorNext(iter), entry != 0 {
        defer { IOObjectRelease(entry) }
        if IOObjectConformsTo(entry, "IOHIDLibUserClient") != 0,
           let creator = property(entry, "IOUserClientCreator") as? String,
           creator.hasSuffix(appClientName) {
            return true
        }
    }
    return false
}

func appRunning() -> Bool {
    let count = proc_listallpids(nil, 0)
    guard count > 0 else { return false }
    var pids = [pid_t](repeating: 0, count: Int(count) + 32)
    let filled = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
    var path = [CChar](repeating: 0, count: Int(MAXPATHLEN))
    for pid in pids.prefix(Int(max(filled, 0))) where pid > 0 {
        if proc_pidpath(pid, &path, UInt32(path.count)) > 0,
           String(cString: path).hasSuffix(appExecutable) {
            return true
        }
    }
    return false
}

/// The app lets go of the deck on purpose while the screen is locked, the
/// display sleeps or another user is on the console; it is only expected to
/// hold it when someone is at this session.
func personAtSession() -> (Bool, String) {
    guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return (false, "no session") }
    if session[kCGSessionOnConsoleKey as String] as? Bool != true { return (false, "session not on console") }
    if session["CGSSessionScreenIsLocked"] as? Bool == true { return (false, "screen locked") }
    if CGDisplayIsAsleep(CGMainDisplayID()) != 0 { return (false, "display asleep") }
    return (true, "")
}

// MARK: - Recovery

var resetTimes: [Date] = []
var limitReported = false

func reenumerate(_ deck: Deck) -> Bool {
    do {
        // The device object releases the service reference it is given; give it its own.
        IOObjectRetain(deck.service)
        let device = try IOUSBHostDevice(__ioService: deck.service, options: [], queue: nil, interestHandler: nil)
        defer { device.destroy() }
        try device.reset()
        return true
    } catch {
        log("reset failed for \(deck.serial): \(error.localizedDescription)")
        return false
    }
}

func recover(_ deck: Deck) {
    resetTimes.removeAll { Date().timeIntervalSince($0) > resetWindow }
    guard resetTimes.count < resetLimit else {
        // Said once per window: the app may log often while the deck stays unheld.
        if !limitReported {
            log("deck \(deck.serial) still not held, but \(resetLimit) resets already ran in \(Int(resetWindow / 60)) min; waiting")
            limitReported = true
        }
        return
    }
    limitReported = false
    resetTimes.append(Date())
    if reenumerate(deck) { log("deck \(deck.serial) not held by the app; re-enumerated it") }
}

// MARK: - Checks

let queue = DispatchQueue(label: "streamdeck-reconnect")
var checkPending = false

/// Unheld decks, when the app runs and someone is at the session.
func unheldDecks() -> [Deck] {
    guard appRunning(), personAtSession().0 else { return [] }
    var unheld: [Deck] = []
    for deck in decks() {
        if appHolds(deck) { IOObjectRelease(deck.service) } else { unheld.append(deck) }
    }
    return unheld
}

func check() {
    checkPending = false
    let suspects = unheldDecks()
    guard !suspects.isEmpty else { return }
    let ids = Set(suspects.map(\.entryID))
    release(suspects)
    // Confirm later: the app may still be inside its attach wait.
    queue.asyncAfter(deadline: .now() + confirmDelay) {
        let still = unheldDecks()
        for deck in still where ids.contains(deck.entryID) { recover(deck) }
        release(still)
    }
}

func scheduleCheck() {
    guard !checkPending else { return }
    checkPending = true
    queue.asyncAfter(deadline: .now() + checkDelay, execute: check)
}

// MARK: - Watching the app's log

var logSource: DispatchSourceFileSystemObject?

func watchLog() {
    let fd = open(appLog, O_EVTONLY)
    guard fd >= 0 else {
        // The app has not written its log yet, or is rotating it.
        queue.asyncAfter(deadline: .now() + 5, execute: watchLog)
        return
    }
    let source = DispatchSource.makeFileSystemObjectSource(
        fileDescriptor: fd, eventMask: [.write, .extend, .delete, .rename, .revoke], queue: queue)
    source.setEventHandler {
        scheduleCheck()
        if !source.data.isDisjoint(with: [.delete, .rename, .revoke]) {
            source.cancel()
            queue.asyncAfter(deadline: .now() + 1, execute: watchLog)
        }
    }
    source.setCancelHandler { close(fd) }
    logSource = source
    source.resume()
}

// MARK: - Entry

func printStatus() {
    let all = decks()
    if all.isEmpty { print("no Stream Deck on USB") }
    for deck in all { print("deck \(deck.serial): \(appHolds(deck) ? "held by the app" : "not held by the app")") }
    let (present, why) = personAtSession()
    print("app running: \(appRunning() ? "yes" : "no"); person at session: \(present ? "yes" : "no (\(why))")")
    release(all)
}

setvbuf(stdout, nil, _IOLBF, 0)
switch CommandLine.arguments.dropFirst().first {
case nil, "run":
    queue.async {
        let all = decks()
        let (present, why) = personAtSession()
        log("started; decks held by the app: \(all.filter(appHolds).count)/\(all.count); "
            + "app running: \(appRunning()); person at session: \(present ? "yes" : why)")
        release(all)
        watchLog()
        scheduleCheck()
    }
    dispatchMain()
case "status":
    printStatus()
case "reset":
    let all = decks()
    for deck in all { print("deck \(deck.serial): \(reenumerate(deck) ? "re-enumerated" : "failed")") }
    if all.isEmpty { print("no Stream Deck on USB") }
default:
    print("usage: streamdeck-reconnect [run|status|reset]")
    exit(2)
}
