import Foundation

extension OabiText {
    public static func mac(_ english: String, _ thai: String) -> String { isThai ? thai : english }

    static func macString(_ key: String) -> String? {
        switch key {
        case "mac_accessibility_needed":
            mac("Whole Session needs Accessibility access before it can capture keys.",
                "ต้องอนุญาตการช่วยการเข้าถึงก่อนจับคีย์ทั้งระบบ")
        case "mac_capture_failed":
            mac("Unable to start key capture.", "ไม่สามารถเริ่มจับคีย์ได้")
        case "mac_input_monitoring_needed":
            mac("Caps Lock chords need Input Monitoring permission.",
                "ต้องอนุญาตการตรวจสอบการป้อนข้อมูลเพื่อใช้ Caps Lock ร่วมกับปุ่มอื่น")
        case "mac_controlling_local":
            mac("Controlling this Mac", "กลับมาควบคุม Mac เครื่องนี้")
        case "mac_connect_failed":
            mac("Unable to reach the Oabi Remote server. Check the internet connection. Retrying…",
                "ติดต่อเซิร์ฟเวอร์ Oabi Remote ไม่ได้ ตรวจสอบอินเทอร์เน็ต กำลังลองใหม่…")
        case "mac_file_incoming":
            mac("The other computer wants to send a file: %1$@", "คอมพิวเตอร์อีกเครื่องต้องการส่งไฟล์ %1$@")
        case "mac_decode_error":
            mac("Protocol decode failed.", "อ่านข้อมูลโปรโตคอลไม่สำเร็จ")
        default: nil
        }
    }
}
