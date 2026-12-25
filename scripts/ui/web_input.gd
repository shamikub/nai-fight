# 手機瀏覽器的文字輸入：點到輸入框時，在畫面上方開網頁自己的 <input>，確定後把文字填回去。
# 引擎內建的鍵盤打不了注音、拼音這類要選字的字。只接觸控：滑鼠、實體鍵盤和 App 照舊走 LineEdit。
extends Node

# 鍵盤只能在觸控事件當下叫出來（iPhone 的限制），遊戲要到下一格才收到點擊，所以判斷點到哪裡也在網頁做。
const PAGE := """
(() => {
	if (window.naijiaInput) return;
	const fields = new Map(), canvas = document.getElementById('canvas');
	let box = null;
	const hit = (t) => {
		const c = canvas.getBoundingClientRect();
		const x = (t.clientX - c.left) / c.width, y = (t.clientY - c.top) / c.height;
		for (const [id, f] of fields) {
			const r = f.cfg.rect;
			if (x >= r[0] && y >= r[1] && x <= r[0] + r[2] && y <= r[1] + r[3]) return id;
		}
		return null;
	};
	const place = () => {
		const v = window.visualViewport;
		if (!box || !v) return;
		Object.assign(box.el.style, { left: v.offsetLeft + 'px', top: v.offsetTop + 'px', width: v.width + 'px', height: v.height + 'px' });
	};
	const close = (value) => {
		if (!box) return;
		const { id, el, input } = box;
		box = null;
		input.blur();
		el.remove();
		window.scrollTo(0, 0);
		canvas.focus();
		if (value !== null && fields.has(id)) fields.get(id).done(value);
	};
	const make = (tag, css, props) => {
		const e = Object.assign(document.createElement(tag), props);
		e.style.cssText = css;
		return e;
	};
	const button = (text, bg, fg, type) => make('button', 'flex:none;border:0;border-radius:6px;padding:0 14px;height:44px;font:700 16px sans-serif;background:' + bg + ';color:' + fg, { textContent: text, type });
	const open = (id) => {
		const cfg = fields.get(id).cfg;
		const el = make('div', 'position:fixed;left:0;top:0;width:100%;height:100%;z-index:10;background:rgba(2,6,16,.75);touch-action:none', { id: 'naijia-input' });
		const form = make('form', 'display:flex;flex-wrap:wrap;gap:8px;align-items:center;padding:8px max(8px,env(safe-area-inset-right)) 8px max(8px,env(safe-area-inset-left));background:#07111f;border-bottom:2px solid #29d3ff', { noValidate: true });
		const input = make('input', 'flex:1 1 160px;min-width:0;height:44px;box-sizing:border-box;padding:0 12px;font:20px sans-serif;background:#030812;color:#eaf6ff;border:2px solid #29d3ff;border-radius:6px;outline:0', {
			type: cfg.secret ? 'password' : 'text', value: cfg.value, placeholder: cfg.placeholder,
			autocomplete: 'off', autocapitalize: 'off', spellcheck: false, enterKeyHint: 'done',
		});
		input.setAttribute('autocorrect', 'off');
		input.setAttribute('aria-label', cfg.title);
		// 字數上限在填回遊戲時才裁：設在 input 上會把還在組字的注音截掉
		form.append(make('label', 'flex:none;color:#eaf6ff;font:700 16px sans-serif', { textContent: cfg.title }), input);
		if (cfg.secret) {
			const peek = button('顯示', '#16263d', '#29d3ff', 'button');
			peek.addEventListener('mousedown', (e) => e.preventDefault());  // 不要讓鍵盤收起來
			peek.addEventListener('click', () => {
				input.type = input.type === 'password' ? 'text' : 'password';
				peek.textContent = input.type === 'password' ? '顯示' : '隱藏';
			});
			form.append(peek);
		}
		const cancel = button('取消', '#16263d', '#eaf6ff', 'button');
		cancel.addEventListener('click', () => close(null));
		form.append(cancel, button('確定', '#29d3ff', '#04101c', 'submit'));
		form.addEventListener('submit', (e) => { e.preventDefault(); close(input.value); });
		// 選字中的 Enter 是給輸入法的
		input.addEventListener('keydown', (e) => { if (e.key === 'Enter' && (e.isComposing || e.keyCode === 229)) e.preventDefault(); });
		el.append(form);
		document.body.append(el);
		box = { id, el, input };
		place();
		input.focus();
	};
	// 欄位上的觸控整段攔下來不給遊戲：遊戲的 LineEdit 一拿到點擊，就會把焦點搶去它自己的輸入元素
	const held = new Map();
	const swallow = (e) => { e.preventDefault(); e.stopImmediatePropagation(); };
	const on = (type, handler) => addEventListener(type, handler, { capture: true, passive: false });
	on('touchstart', (e) => {
		for (const t of e.changedTouches) {
			const id = box || e.target !== canvas ? null : hit(t);
			if (id === null) continue;
			held.set(t.identifier, { id, x: t.clientX, y: t.clientY });
			swallow(e);
		}
	});
	on('touchmove', (e) => { if ([...e.changedTouches].some((t) => held.has(t.identifier))) swallow(e); });
	on('touchcancel', (e) => { for (const t of e.changedTouches) if (held.delete(t.identifier)) swallow(e); });
	on('touchend', (e) => {
		for (const t of e.changedTouches) {
			const s = held.get(t.identifier);
			if (!held.delete(t.identifier)) continue;
			swallow(e);
			if (hit(t) === s.id && Math.hypot(t.clientX - s.x, t.clientY - s.y) <= 24) open(s.id);
		}
	});
	if (window.visualViewport) {
		visualViewport.addEventListener('resize', place);
		visualViewport.addEventListener('scroll', place);
	}
	window.naijiaInput = {
		update(id, json, done) { fields.set(id, { cfg: JSON.parse(json), done }); },
		remove(id) {
			fields.delete(id);
			if (box && box.id === id) close(null);
		},
	};
})();
"""

var field: LineEdit
var title := ""
var _page: JavaScriptObject
var _done: JavaScriptObject
var _sent := ""

static func attach(target: LineEdit, label: String) -> void:
	if not OS.has_feature("web"):
		return
	var node: Node = new()
	node.field = target
	node.title = label
	target.add_child(node)

func _ready() -> void:
	JavaScriptBridge.eval(PAGE, true)
	_page = JavaScriptBridge.get_interface("naijiaInput")
	_done = JavaScriptBridge.create_callback(_on_done)

# 欄位在畫面上的位置（佔整個畫面的比例）和目前內容，有變才送給網頁
func _process(_delta: float) -> void:
	var now := ""
	if field.is_visible_in_tree() and field.editable:
		var to_window := field.get_viewport().get_final_transform() * field.get_global_transform_with_canvas()
		var r := to_window * Rect2(Vector2.ZERO, field.size)
		var whole := Vector2(field.get_window().size)
		now = JSON.stringify({"rect": [r.position.x / whole.x, r.position.y / whole.y, r.size.x / whole.x, r.size.y / whole.y],
			"value": field.text, "secret": field.secret, "title": title, "placeholder": field.placeholder_text})
	if now == _sent:
		return
	_sent = now
	if now == "":
		_page.remove(get_instance_id())
	else:
		_page.update(get_instance_id(), now, _done)

func _on_done(args: Array) -> void:
	var text := str(args[0])
	field.text = text.left(field.max_length) if field.max_length > 0 else text
	field.release_focus()
	field.text_changed.emit(field.text)
	field.text_submitted.emit(field.text)
