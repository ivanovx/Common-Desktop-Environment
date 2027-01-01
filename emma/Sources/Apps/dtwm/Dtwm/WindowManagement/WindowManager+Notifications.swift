import EDSVersion
import EDSGeometry
import MotifX11
import EDSBus
import CX11
import DtwmCore
import Foundation
import MotifGraphics

// org.freedesktop.Notifications: dtwm is the notification server of the
// desktop, on the bus connection it has anyway.
extension WindowManager {
    enum Service {
        static let name = "org.freedesktop.Notifications"
        static let path = "/org/freedesktop/Notifications"
        static let members = ["Notify", "CloseNotification", "GetCapabilities", "GetServerInformation"]
    }

    /// Takes the service, unless another program (dunst, mako) has it.
    func startNotifications(on bus: DesktopBus) {
        let mailbox = mailbox
        do {
            try bus.serve(name: Service.name, interface: Service.name, members: Service.members) { [weak self] request in
                switch request.member {
                case "GetCapabilities": request.reply(values: [.strings(["actions", "body", "icon-static", "persistence"])])
                case "GetServerInformation":
                    request.reply(values: [.string("dtwm"), .string(EDSVersion.shortName), .string(EDSVersion.string), .string("1.2")])
                case "Notify":
                    let values = request.values
                    guard let (item, image, replacing) = Self.notification(values) else {
                        return request.fail("wrong arguments")
                    }
                    mailbox.post {
                        guard let self else { return request.fail() }
                        request.reply(values: [.uint32(self.notify(item, image: image, replacing: replacing))])
                    }
                default:
                    let id = request.values.first?.integer ?? 0
                    mailbox.post {
                        self?.notifications?.close(UInt32(truncatingIfNeeded: id), .closed)
                        request.reply(values: [])
                    }
                }
            }
        } catch {
            report("notifications are shown by another program: \(error)")
        }
    }

    private func notify(_ item: DesktopNotification, image: NotificationImage?, replacing: UInt32) -> UInt32 {
        if notifications == nil {
            let presenter = NotificationPresenter(blitter: blitter, root: root, router: router, icons: desktopIcons,
                                                  scheduler: scheduler, mailbox: mailbox)
            presenter.report = { [weak self] event in
                let (member, id, value): (String, UInt32, BusValue) = switch event {
                case .closed(let id, let reason): ("NotificationClosed", id, .uint32(reason.rawValue))
                case .action(let id, let key): ("ActionInvoked", id, .string(key))
                }
                self?.desktopBus?.emit(path: Service.path, interface: Service.name, member: member, [.uint32(id), value])
            }
            notifications = presenter
        }
        return notifications?.show(item, image: image, replacing: replacing, in: notificationArea) ?? 0
    }

    /// In logical pixels.
    var notificationArea: PixelRect {
        let area = workarea()
        return PixelRect(x: DisplayScale.logical(area.x), y: DisplayScale.logical(area.y), width: DisplayScale.logical(area.width),
                         height: DisplayScale.logical(area.height))
    }

    /// Notify(app_name, replaces_id, app_icon, summary, body, actions, hints, expire_timeout)
    private static func notification(_ values: [BusValue]) -> (DesktopNotification, NotificationImage?, UInt32)? {
        guard values.count >= 8, let application = values[0].string, let replacing = values[1].integer,
              var icon = values[2].string, let summary = values[3].string, let body = values[4].string,
              let timeout = values[7].integer else { return nil }
        let hints = values[6].dictionary ?? [:]
        let pixels = (hints["image-data"] ?? hints["image_data"] ?? hints["icon_data"])?.list ?? []
        var image: NotificationImage?
        if pixels.count == 7, let bytes = pixels[6].bytes {
            let numbers = pixels.map { $0.integer ?? 0 }
            image = NotificationImage(width: numbers[0], height: numbers[1], stride: numbers[2],
                                      channels: numbers[5], bits: numbers[4], bytes: bytes)
        }
        if let path = (hints["image-path"] ?? hints["image_path"])?.string, !path.isEmpty { icon = path }
        if icon.isEmpty, let entry = hints["desktop-entry"]?.string { icon = entry }
        if icon.hasPrefix("file://") { icon = URL(string: icon)?.path ?? "" }
        let urgency = hints["urgency"]?.integer.flatMap(DesktopNotification.Urgency.init) ?? .normal
        return (DesktopNotification(application: application, icon: icon, summary: summary, body: body,
                                    actions: values[5].strings ?? [], urgency: urgency,
                                    timeout: Int32(clamping: timeout)),
                image, UInt32(truncatingIfNeeded: replacing))
    }
}
