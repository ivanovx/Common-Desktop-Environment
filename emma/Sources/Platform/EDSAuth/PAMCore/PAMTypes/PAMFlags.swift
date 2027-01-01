public enum PAMFlags {
    public static let silent: Int32 = 0x8000
    public static let disallowNullAuthToken: Int32 = 0x1
    public static let establishCredentials: Int32 = 0x2
    public static let deleteCredentials: Int32 = 0x4
    public static let reinitializeCredentials: Int32 = 0x8
    public static let refreshCredentials: Int32 = 0x10
    public static let changeExpiredAuthToken: Int32 = 0x20
    public static let preliminaryPasswordCheck: Int32 = 0x4000
    public static let updateAuthToken: Int32 = 0x2000
    public static let dataReplace: Int32 = 0x2000_0000
}
