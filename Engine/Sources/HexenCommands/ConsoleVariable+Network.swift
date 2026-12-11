// SPDX-License-Identifier: GPL-2.0-or-later
// Names and defaults follow Raven Software's HeXen II NET_MAIN.C. No network play (design doc D-51): nothing reads
// these, but they stay registered because the variable catalogue is compared with the C engine's (A1.1).

extension ConsoleVariable {
    public static let messageTimeout = ConsoleVariable("net_messagetimeout", defaultValue: "300")
    public static let hostName = ConsoleVariable("hostname", defaultValue: "UNNAMED")
    public static let serialPort = ConsoleVariable("_config_com_port", defaultValue: "0x3f8", isArchived: true)
    public static let serialInterrupt = ConsoleVariable("_config_com_irq", defaultValue: "4", isArchived: true)
    public static let serialBaudRate = ConsoleVariable("_config_com_baud", defaultValue: "57600", isArchived: true)
    public static let serialModem = ConsoleVariable("_config_com_modem", defaultValue: "1", isArchived: true)
    public static let modemDialType = ConsoleVariable("_config_modem_dialtype", defaultValue: "T", isArchived: true)
    public static let modemClear = ConsoleVariable("_config_modem_clear", defaultValue: "ATZ", isArchived: true)
    public static let modemInitialization = ConsoleVariable("_config_modem_init", defaultValue: "", isArchived: true)
    public static let modemHangUp = ConsoleVariable("_config_modem_hangup", defaultValue: "AT H", isArchived: true)
    public static let allowMultipleConnections = ConsoleVariable(
        "net_allowmultiple", defaultValue: "0", isArchived: true)
}
