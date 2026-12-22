import Foundation

/// What «Попълни» types into ЕПОРД's «Добавяне на мероприятие» for one ФБ
/// (#780). ЕПОРД is БАБХ's Angular app; its form's controls are named
/// `start_date`, `end_date`, `area`, `crop`, and `product{n}` / `dose{n}` for
/// each product (read from its public script, 2026-12-20).
///
/// The farmer opens the form and clicks the block on ЕПОРД's map themselves;
/// this fills what follows and NEVER presses «Запиши» — the notice is theirs
/// to send (owner, 2026-12-19). Text fields are set the way typing sets them
/// (the native setter, then `input` and `change`), so Angular's form sees the
/// values. The date pickers and the product list are ЕПОРД's own widgets: the
/// script tries them, and says which fields it could not fill so the farmer
/// can see what is left.
enum EpordFill {
    /// What the script reports back, by field.
    struct Result: Decodable, Equatable, Sendable {
        let filled: [String]
        let missing: [String]
        /// False when the page is not ЕПОРД's add form at all.
        let formFound: Bool
    }

    /// Whether the page open is ЕПОРД's own. The web view follows links, and a
    /// spraying's place, time and products are for ЕПОРД's form only. The
    /// script asks the page the same before it does anything, because a view's
    /// `url` can already name the next page while the last one is still shown.
    static func mayFill(_ url: URL?) -> Bool {
        guard let url, let host = Epord.url.host() else { return false }
        return url.scheme?.lowercased() == "https" && url.host()?.lowercased() == host
    }

    /// ЕПОРД's own date-time format (`nzFormat`): «24.12.2026 07:00».
    static func epordTime(_ date: Date) -> String {
        BgDate.epordDateTime(date)
    }

    /// The decare figure as ЕПОРД's number field takes it: a dot, up to two
    /// decimals, no grouping.
    static func number(_ value: Double) -> String {
        let rounded = (value * 100).rounded() / 100
        if rounded == rounded.rounded() { return String(Int(rounded)) }
        // «7.50» → «7.5»: what a person would type.
        var text = String(format: "%.2f", rounded).replacingOccurrences(of: ",", with: ".")
        while text.hasSuffix("0") { text.removeLast() }
        return text
    }

    /// A JavaScript string literal, safe for any text: JSON-encoded.
    static func literal(_ text: String) -> String {
        let data = (try? JSONEncoder().encode(text)) ?? Data("\"\"".utf8)
        return String(decoding: data, as: UTF8.self)
    }

    /// The script for one block of a notice. Runs in ЕПОРД's page; returns
    /// a `Result` as JSON.
    static func script(notice: EpordAPI.Notice, block: EpordAPI.Block) -> String {
        let crop = block.crops.joined(separator: ", ")
        let products = notice.products.map { p in
            "{name:\(literal(p.productName)),dose:\(literal(number(p.dosePerDka)))}"
        }.joined(separator: ",")
        return """
        (async () => {
          const filled = [], missing = [];
          if (location.protocol !== 'https:' || location.hostname !== \(literal(Epord.url.host() ?? ""))) return JSON.stringify({ filled, missing, formFound: false });
          const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
          const control = (name) => document.querySelector('[formcontrolname="' + name + '"]');
          const input = (name) => { const el = control(name); if (!el) return null; return el.tagName === 'INPUT' ? el : el.querySelector('input'); };
          const type = (el, value) => {
            const set = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set;
            set.call(el, value);
            el.dispatchEvent(new Event('input', { bubbles: true }));
            el.dispatchEvent(new Event('change', { bubbles: true }));
            el.dispatchEvent(new Event('blur', { bubbles: true }));
          };
          const fill = (name, value, label) => { const el = input(name); if (!el) { missing.push(label); return false; } type(el, value); filled.push(label); return true; };
          if (!control('area') && !control('start_date')) return JSON.stringify({ filled, missing, formFound: false });
          // The dates: typed into the picker's own field, then Enter, as a person would.
          for (const [name, value, label] of [['start_date', \(literal(epordTime(notice.startAt))), 'Начало'], ['end_date', \(literal(epordTime(notice.endAt))), 'Край']]) {
            const el = input(name);
            if (!el) { missing.push(label); continue; }
            el.removeAttribute('readonly');
            el.focus(); type(el, value);
            el.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', bubbles: true }));
            await sleep(150);
            (el.value === value ? filled : missing).push(label);
          }
          fill('area', \(literal(number(block.areaDka))), 'Площ');
          fill('crop', \(literal(crop)), 'Култура');
          // The products: as many rows as there are products, then each one's
          // name searched in ЕПОРД's list and its dose typed.
          const products = [\(products)];
          const addRow = () => Array.from(document.querySelectorAll('button, a')).find((b) => /Добави нов препарат/i.test(b.textContent || ''));
          for (let i = 0; i < products.length; i++) {
            if (!control('product' + i) && addRow()) { addRow().click(); await sleep(200); }
            const select = control('product' + i);
            let picked = false;
            if (select) {
              select.click(); await sleep(150);
              const search = select.querySelector('input');
              if (search) { type(search, products[i].name); await sleep(500); }
              const wanted = products[i].name.toLowerCase();
              const option = Array.from(document.querySelectorAll('.ant-select-dropdown-menu-item, .ant-select-item-option, nz-option-item'))
                .find((o) => (o.textContent || '').trim().toLowerCase().startsWith(wanted));
              if (option) { option.click(); picked = true; await sleep(150); }
            }
            (picked ? filled : missing).push('Препарат ' + (i + 1));
            fill('dose' + i, products[i].dose, 'Доза ' + (i + 1));
          }
          return JSON.stringify({ filled, missing, formFound: true });
        })()
        """
    }
}
