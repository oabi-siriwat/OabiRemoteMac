# Oabi Remote สำหรับ Mac

[English](README.md)

ใช้ Mac ควบคุมคอมพิวเตอร์ Windows ที่ใช้ NVDA ฟังเสียง NVDA ของคอมผ่าน VoiceOver หรือเสียงของ Mac เอง ใช้กับ add-on Oabi Remote ของ NVDA ได้ และใช้กับ NVDA Remote แบบเดิมได้ด้วย เชื่อมต่อกับ server oabi.net เท่านั้น

Oabi Remote สำหรับ Mac พอร์ตมาจาก VO NVDA Remote โดย Itsawat Banlawanich (Peetchy), github.com/Peetchy/VoiceOverNVDARemote ขอขอบคุณสำหรับแอปต้นฉบับและการอนุญาตให้นำมาต่อยอด

## ดาวน์โหลด

https://github.com/oabi-siriwat/OabiRemoteMac/releases/latest/download/OabiRemoteMac.zip

## สิ่งที่ต้องมี

- Mac ที่ใช้ macOS 14 (Sonoma) ขึ้นไป ใช้ได้ทั้งชิป Apple และ Intel
- ที่คอม Windows: NVDA ที่ลง add-on Oabi Remote หรือ NVDA Remote แบบเดิม (สำหรับ "เชื่อมต่อกับ Remote แบบเดิม")

## ติดตั้งและเปิดครั้งแรก

1. แตกไฟล์ OabiRemoteMac.zip แล้วย้าย Oabi Remote.app ไปไว้ในโฟลเดอร์ Applications
2. เปิดแอป แอปนี้ไม่ได้มีใบรับรองของ Apple ครั้งแรก macOS จะบอกว่าตรวจสอบผู้พัฒนาไม่ได้
3. เปิด System Settings (การตั้งค่าระบบ) เลือก Privacy & Security (ความเป็นส่วนตัวและความปลอดภัย) เลื่อนลงไปที่ข้อความเรื่อง Oabi Remote แล้วกด Open Anyway (เปิดต่อไป) แล้วยืนยัน macOS จะจำไว้

## เชื่อมต่อ

1. ที่คอม Windows ใน NVDA เปิดเมนู Tools, Oabi Remote, Connect เลือก "Allow this computer to be controlled" แล้วใส่ key
2. ที่ Mac ใส่ key เดียวกัน (ยาวได้ไม่เกิน 128 ไบต์ ช่องว่างก็นับด้วย)
3. เลือกประเภทการเชื่อมต่อ ทั้งสองเครื่องควรเลือกแบบเดียวกัน
4. กดเชื่อมต่อ พออีกเครื่องเข้ามาแล้ว กด "ควบคุมคอมพิวเตอร์" ปุ่มที่กดจะไปที่ Windows กดอีกครั้งหรือกดปุ่มสลับ เพื่อกลับมาใช้ Mac

key หนึ่งอันใช้ได้แค่คู่เดียว ถ้ามีคนใช้ key นั้นอยู่แล้ว แอปจะบอกให้เปลี่ยน key

## ประเภทการเชื่อมต่อ

- เชื่อมต่อปกติ: ควบคุมอย่างเดียว (ส่งปุ่ม ฟังเสียง NVDA และ clipboard) เป็นค่าเริ่มต้น
- เชื่อมต่อแบบใช้ทั้งไมค์และส่งไฟล์: ควบคุมได้ พูดคุยผ่านไมค์ได้ และส่งไฟล์ได้
- เชื่อมต่อแบบเปิดไมค์อย่างเดียว: ควบคุมได้และพูดคุยผ่านไมค์ได้
- เชื่อมต่อแบบส่งไฟล์อย่างเดียว: ควบคุมได้และส่งไฟล์ได้
- เชื่อมต่อกับ Remote แบบเดิม: สำหรับคอม Windows ที่ไม่ได้ลง add-on Oabi Remote แต่ใช้ NVDA Remote แบบเดิม คอมเครื่องนั้นต้องใช้ server oabi.net พอร์ต 6837 และ key เดียวกัน ควบคุมได้อย่างเดียว การเชื่อมต่อแบบใหม่ปลอดภัยกว่า เพราะ key ไม่ถูกส่งไปที่ server เลย ใช้แบบเดิมเฉพาะตอนที่จำเป็น

ไมค์กับการส่งไฟล์จะใช้ได้ก็ต่อเมื่อทั้งสองเครื่องอนุญาต

## ไมค์ ไฟล์ และ clipboard

- ไมค์ปิดอยู่เสมอตอนเชื่อมต่อ ต้องเปิดเอง ครั้งแรก macOS จะถามขออนุญาตใช้ไมค์
- ส่งไฟล์: ส่งได้ทีละไฟล์ ไม่เกิน 700 MB อีกฝั่งจะถูกถามก่อน ถ้า Windows ส่งไฟล์มา แอปจะถาม ถ้าตอบ Yes ไฟล์จะอยู่ในโฟลเดอร์ Downloads
- ส่ง clipboard: ส่งข้อความใน clipboard ของ Mac ไปที่ Windows ข้อความที่ Windows ส่งมาจะอยู่ใน clipboard ของ Mac
- ปิดเสียงเครื่องระยะไกล: หยุดพูดสิ่งที่คอม Windows พูด
- ส่ง Control+Alt+Delete: ส่ง Control+Alt+Delete ไปที่ Windows

## ปุ่มลัด

ปุ่ม NVDA เลือกได้ว่าจะเป็น Insert หรือ Caps Lock (ตั้งที่ "ปุ่ม NVDA") ปุ่ม Option คือ Alt ปุ่มเหล่านี้ทำงานที่ Mac ไม่ถูกส่งไปที่ Windows

- NVDA+Option+Tab: ควบคุมคอมพิวเตอร์ / หยุดควบคุม
- NVDA+Option+M: เปิดหรือปิดไมค์
- NVDA+Option+F: ส่งไฟล์
- NVDA+Option+End: ส่ง clipboard
- NVDA+Option+Home: ปิดหรือเปิดเสียงเครื่องระยะไกล
- NVDA+Option+Delete (Forward Delete): ส่ง Control+Alt+Delete
- NVDA+Option+Page Down: ยกเลิกการเชื่อมต่อ

ปุ่มสลับ: F12 (ค่าเริ่มต้น) หรือ Control+Command+ปุ่ม backtick ก็ใช้สลับการควบคุมได้ ถ้าจะส่ง F12 ไปที่ Windows ให้กดปุ่ม "ส่ง F12"

การรับปุ่ม: "เฉพาะแอป" รับปุ่มเฉพาะตอนที่หน้าต่าง Oabi Remote อยู่ข้างหน้า "ทั้งระบบ" รับปุ่มทุกที่ แต่ต้องอนุญาต Accessibility (การช่วยการเข้าถึง) ใน System Settings ถ้าใช้ Caps Lock เป็นปุ่ม NVDA ร่วมกับปุ่มอื่น ต้องอนุญาต Input Monitoring (การตรวจสอบการป้อนข้อมูล) ด้วย ปุ่ม "กำหนดการแมปปุ่ม" ใช้ตั้งว่าปุ่ม Command, Option, Control ของ Mac จะเป็นปุ่มอะไรบน Windows (ค่าเริ่มต้น Command เป็น Alt และ Option เป็นปุ่ม Windows)

## เสียงพูด

เลือก VoiceOver หรือ TTS (เสียงของ Mac) ที่ "เสียงพูด" แอปจะเป็นภาษาไทยเมื่อตั้งภาษาของ Mac เป็นภาษาไทย

## ยังไม่ได้ทดสอบ

เวอร์ชันนี้ build ผ่านและผ่านการทดสอบอัตโนมัติแล้ว แต่ยังไม่ได้ลองบน Mac จริง ทั้ง VoiceOver, ปุ่ม, ไมค์, การส่งไฟล์ และการอัปเดต ยังต้องทดสอบ ถ้าเจออะไรใช้ไม่ได้ บอกได้เลยครับ

## สัญญาอนุญาต

GPL-2 (ดูไฟล์ LICENSE) เสียงของ NVDA มาจาก NVDA (GPL-2) เสียงแจ้งการเชื่อมต่อมาจาก add-on Oabi Remote ของ NVDA ส่วน Opus 1.5.2 ใช้สัญญาอนุญาตของ Xiph.Org
