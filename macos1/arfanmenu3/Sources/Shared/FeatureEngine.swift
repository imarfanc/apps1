import Foundation

protocol FeatureEngine: AnyObject {
    var isRunning: Bool { get }
    var diagnostic: String? { get }
    func start()
    func stop()
}
