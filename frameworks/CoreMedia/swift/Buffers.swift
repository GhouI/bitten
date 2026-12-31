// What sample buffers and format descriptions say about themselves.
@_exported import CoreMedia

extension CMSampleBuffer {
  public var isValid: Bool { return CMSampleBufferIsValid(self) != 0 }
  public var imageBuffer: CVImageBuffer? { return CMSampleBufferGetImageBuffer(self) }
  public var dataBuffer: CMBlockBuffer? { return CMSampleBufferGetDataBuffer(self) }
  public var formatDescription: CMFormatDescription? { return CMSampleBufferGetFormatDescription(self) }
  public var numSamples: Int { return CMSampleBufferGetNumSamples(self) }
  public var totalSampleSize: Int { return CMSampleBufferGetTotalSampleSize(self) }
  public var duration: CMTime { return CMSampleBufferGetDuration(self) }
  public var presentationTimeStamp: CMTime { return CMSampleBufferGetPresentationTimeStamp(self) }
  public var decodeTimeStamp: CMTime { return CMSampleBufferGetDecodeTimeStamp(self) }
  public var outputPresentationTimeStamp: CMTime { return CMSampleBufferGetOutputPresentationTimeStamp(self) }
}

extension CMFormatDescription {
  public struct MediaType: RawRepresentable, Hashable, Sendable {
    public let rawValue: FourCharCode
    public init(rawValue: FourCharCode) { self.rawValue = rawValue }
    public static var video: MediaType { return MediaType(rawValue: 0x7669_6465) }
    public static var audio: MediaType { return MediaType(rawValue: 0x736f_756e) }
    public static var muxed: MediaType { return MediaType(rawValue: 0x6d75_7878) }
    public static var text: MediaType { return MediaType(rawValue: 0x7465_7874) }
    public static var closedCaption: MediaType { return MediaType(rawValue: 0x636c_6370) }
    public static var subtitle: MediaType { return MediaType(rawValue: 0x7362_746c) }
    public static var timeCode: MediaType { return MediaType(rawValue: 0x746d_6364) }
    public static var metadata: MediaType { return MediaType(rawValue: 0x6d65_7461) }
  }
  public struct MediaSubType: RawRepresentable, Hashable, Sendable {
    public let rawValue: FourCharCode
    public init(rawValue: FourCharCode) { self.rawValue = rawValue }
    public static var h264: MediaSubType { return MediaSubType(rawValue: 0x6176_6331) }
    public static var hevc: MediaSubType { return MediaSubType(rawValue: 0x6876_6331) }
    public static var jpeg: MediaSubType { return MediaSubType(rawValue: 0x6a70_6567) }
    public static var linearPCM: MediaSubType { return MediaSubType(rawValue: 0x6c70_636d) }
    public static var mpeg4AAC: MediaSubType { return MediaSubType(rawValue: 0x6161_6320) }
    public static var ac3: MediaSubType { return MediaSubType(rawValue: 0x6163_2d33) }
    public static var enhancedAC3: MediaSubType { return MediaSubType(rawValue: 0x6563_2d33) }
  }
  public var mediaType: MediaType { return MediaType(rawValue: CMFormatDescriptionGetMediaType(self)) }
  public var mediaSubType: MediaSubType { return MediaSubType(rawValue: CMFormatDescriptionGetMediaSubType(self)) }
  public var audioStreamBasicDescription: AudioStreamBasicDescription? {
    return CMAudioFormatDescriptionGetStreamBasicDescription(self)?.pointee
  }
}
