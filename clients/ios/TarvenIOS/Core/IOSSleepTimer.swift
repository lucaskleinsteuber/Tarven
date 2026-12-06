import Foundation

enum IOSSleepTimer: Equatable, Sendable {
  case off, endOfEpisode
  case minutes(Int)

  var title: String { title(isEpisode: true) }

  func title(isEpisode: Bool) -> String {
    switch self {
    case .off: "Off"
    case .endOfEpisode: isEpisode ? "At End of Episode" : "At End of Movie"
    case .minutes(let value): "\(value) minutes"
    }
  }
}
