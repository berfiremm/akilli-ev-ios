import SwiftUI
import Combine
import CoreBluetooth

final class EvBluetooth: NSObject, ObservableObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    @Published var durum = "Bağlı değil"
    @Published var bagli = false
    @Published var bulunanlar: [CBPeripheral] = []
    @Published var sicaklik: Int?
    @Published var kapiAcik = false
    @Published var pencereAcik = false
    @Published var kombiAcik = false
    @Published var isiklar = [false, false, false] // salon, yatak, koridor

    private var merkez: CBCentralManager!
    private var cihaz: CBPeripheral?
    private var yazma: CBCharacteristic?
    private var tampon = Data()

    override init() {
        super.init()
        merkez = CBCentralManager(delegate: self, queue: .main)
    }

    func ara() {
        guard merkez.state == .poweredOn else {
            durum = "Bluetooth kapalı veya izin yok"
            return
        }
        bulunanlar = []
        durum = "Aranıyor..."
        merkez.scanForPeripherals(withServices: nil)
    }

    func baglan(_ p: CBPeripheral) {
        merkez.stopScan()
        cihaz = p
        p.delegate = self
        durum = "Bağlanıyor..."
        merkez.connect(p)
    }

    func kes() {
        if let c = cihaz { merkez.cancelPeripheralConnection(c) }
    }

    func gonder(_ komut: String) {
        guard let c = cihaz, let y = yazma, let veri = komut.data(using: .ascii) else { return }
        c.writeValue(veri, for: y, type: y.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse)
    }

    func isikDegistir(_ i: Int) {
        isiklar[i].toggle()
        gonder(isiklar[i] ? ["1", "2", "3"][i] : ["4", "5", "6"][i])
    }

    func tumu(_ ac: Bool) {
        isiklar = [ac, ac, ac]
        gonder(ac ? "A" : "K")
    }

    func kombiDegistir() {
        kombiAcik.toggle()
        gonder(kombiAcik ? "7" : "8")
    }

    func kombiOto() {
        gonder("9")
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if central.state == .poweredOn {
            durum = "Hazır"
        } else {
            sifirla("Bluetooth kapalı veya izin yok")
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover p: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard p.name != nil, !bulunanlar.contains(where: { $0.identifier == p.identifier }) else { return }
        bulunanlar.append(p)
    }

    func centralManager(_ central: CBCentralManager, didConnect p: CBPeripheral) {
        durum = "Servis aranıyor..."
        p.discoverServices([CBUUID(string: "FFE0")])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
        sifirla("Bağlanamadı")
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        sifirla("Bağlantı kesildi")
    }

    private func sifirla(_ mesaj: String) {
        bagli = false
        yazma = nil
        cihaz = nil
        tampon = Data()
        sicaklik = nil
        kapiAcik = false
        pencereAcik = false
        kombiAcik = false
        isiklar = [false, false, false]
        bulunanlar = []
        durum = mesaj
    }

    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        guard let servis = p.services?.first else {
            durum = "Bu cihaz HM-10 değil"
            merkez.cancelPeripheralConnection(p)
            return
        }
        p.discoverCharacteristics(nil, for: servis)
    }

    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        for k in service.characteristics ?? [] {
            if k.properties.contains(.notify) { p.setNotifyValue(true, for: k) }
            if yazma == nil, k.properties.contains(.writeWithoutResponse) || k.properties.contains(.write) { yazma = k }
        }
        bagli = yazma != nil
        durum = bagli ? "Bağlandı: \(p.name ?? "HM-10")" : "Yazma kanalı bulunamadı"
    }

    func peripheral(_ p: CBPeripheral, didUpdateValueFor k: CBCharacteristic, error: Error?) {
        guard let veri = k.value else { return }
        tampon.append(veri)
        while let son = tampon.firstIndex(of: 10) {
            let satir = String(decoding: tampon[..<son], as: UTF8.self)
            tampon = Data(tampon[(son + 1)...])
            coz(satir)
        }
    }

    // Beklenen satir: SIC:24,K:0,P:1,L:100,B:1
    private func coz(_ satir: String) {
        for parca in satir.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ",") {
            let ikili = parca.split(separator: ":")
            guard ikili.count == 2 else { continue }
            let deger = String(ikili[1])
            switch String(ikili[0]) {
            case "SIC": sicaklik = Int(deger)
            case "K": kapiAcik = deger == "1"
            case "P": pencereAcik = deger == "1"
            case "B": kombiAcik = deger == "1"
            case "L": if deger.count == 3 { isiklar = deger.map { $0 == "1" } }
            default: break
            }
        }
    }
}

struct ContentView: View {
    @StateObject private var ev = EvBluetooth()
    private let odalar = ["Salon", "Yatak Odası", "Koridor"]
    private let renkler: [Color] = [.yellow, .red, .green]

    var body: some View {
        NavigationStack {
            List {
                Section("Bağlantı") {
                    Text(ev.durum)
                    if ev.bagli {
                        Button("Bağlantıyı Kes", role: .destructive) { ev.kes() }
                    } else {
                        Button("Cihaz Ara") { ev.ara() }
                        ForEach(ev.bulunanlar, id: \.identifier) { c in
                            Button(c.name ?? "Bilinmeyen") { ev.baglan(c) }
                        }
                    }
                }
                Section("Oda Sıcaklığı & Kombi") {
                    Text(ev.sicaklik.map { "\($0) °C" } ?? "-- °C")
                        .font(.system(size: 44, weight: .bold))
                    Button { ev.kombiDegistir() } label: {
                        HStack {
                            Image(systemName: ev.kombiAcik ? "flame.fill" : "flame")
                                .foregroundColor(ev.kombiAcik ? .orange : .gray)
                            Text("Kombi").foregroundColor(.primary)
                            Spacer()
                            Text(!ev.bagli ? "--" : ev.kombiAcik ? "AÇIK" : "KAPALI")
                                .bold()
                                .foregroundColor(!ev.bagli ? .secondary : ev.kombiAcik ? .orange : .secondary)
                        }
                    }
                    .disabled(!ev.bagli)
                    Button("Otomatik Moda Al (≤ 30 °C)") { ev.kombiOto() }
                        .disabled(!ev.bagli)
                }
                Section("Güvenlik") {
                    guvenlik("Ön Kapı", ev.kapiAcik)
                    guvenlik("Pencere", ev.pencereAcik)
                }
                Section("Aydınlatma") {
                    ForEach(0..<3, id: \.self) { i in
                        Button { ev.isikDegistir(i) } label: {
                            HStack {
                                Image(systemName: ev.isiklar[i] ? "lightbulb.fill" : "lightbulb")
                                    .foregroundColor(ev.isiklar[i] ? renkler[i] : .gray)
                                Text(odalar[i]).foregroundColor(.primary)
                                Spacer()
                                Text(ev.isiklar[i] ? "AÇIK" : "KAPALI").foregroundColor(.secondary)
                            }
                        }
                    }
                    Button("Tümünü Aç") { ev.tumu(true) }
                    Button("Tümünü Kapat") { ev.tumu(false) }
                }
                .disabled(!ev.bagli)
            }
            .navigationTitle("Akıllı Ev")
        }
    }

    private func guvenlik(_ ad: String, _ acik: Bool) -> some View {
        HStack {
            Text(ad)
            Spacer()
            Text(!ev.bagli ? "--" : acik ? "AÇIK (ALARM!)" : "KAPALI").bold()
        }
        .foregroundColor(ev.bagli ? .white : .secondary)
        .listRowBackground(!ev.bagli ? Color(.secondarySystemGroupedBackground) : acik ? Color.red : Color.green)
    }
}

