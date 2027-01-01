/// Something with damage that can wait for the end of an event batch.
public protocol Repaintable: AnyObject {
    func repaintNow()
}
