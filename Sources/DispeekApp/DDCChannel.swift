import CoreGraphics
import DispeekCore
import Foundation

struct DDCChannel: DDCTransport {
    // Only DDCController's queue talks to it.
    private nonisolated(unsafe) let service: CFTypeRef

    static func channels(for displays: [ExternalDisplay]) -> [CGDirectDisplayID: DDCChannel] {
        channels(for: displays.map(\.id))
    }

    static func channels(for ids: [CGDirectDisplayID]) -> [CGDirectDisplayID: DDCChannel] {
        let displays = ids.filter { CGDisplayIsBuiltin($0) == 0 }.compactMap(PrivateDisplay.info)
        guard !displays.isEmpty else { return [:] }
        let services = PrivateDisplay.avServices()
        return ServiceMatcher.match(displays, services.map(\.candidate)).mapValues { DDCChannel(service: services[$0].service) }
    }

    func read(_ vcp: VCP) -> DDCReply {
        // Without a new request, the buffer could still hold an older reply.
        guard send(DDCPacket.get(vcp)) else { return .invalid }
        usleep(50_000)
        var reply = [UInt8](repeating: 0, count: 11)
        guard PrivateDisplay.readI2C(service, &reply) else { return .invalid }
        return DDCPacket.parse(reply, for: vcp)
    }

    func write(_ vcp: VCP, _ value: Int) -> Bool {
        send(DDCPacket.set(vcp, value))
    }

    // Sent twice: monitors can miss one.
    private func send(_ packet: [UInt8]) -> Bool {
        var sent = false
        for _ in 0..<2 {
            usleep(10_000)
            if PrivateDisplay.writeI2C(service, packet) { sent = true }
        }
        return sent
    }
}
