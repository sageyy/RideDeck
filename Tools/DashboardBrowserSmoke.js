'use strict';
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');

function part(source, start, end) {
    const from = source.indexOf(start), to = source.indexOf(end, from);
    assert.ok(from >= 0 && to > from, `missing browser code: ${start}`);
    return source.slice(from, to);
}

const nav = {
    type: 'dashboard', skin: 'navigation', speed: '68', unit: 'km/h', ratio: 0.33,
    ticks: ['0', '55', '110', '165', '220'],
    secondary: {label: 'Lean', value: '+12.4°'}, secondaryLevel: 0.2,
    stats: [{label: 'Altitude', value: '428 m'}, null, {label: 'Weather', value: 'Cloudy 27°C'}],
    map: {wide: [0.09, 0.06, 0.82, 0.78], compact: [0.045, 0.32, 0.91, 0.52], minAspect: 1.25,
          sidebarPercent: 10, sidebarOnRight: false, sideFeather: 0.16, verticalFeather: 0.085},
};

for (const path of ['RideDeck/Services/CarPlayCore/BrowserReceiverPage.swift', 'RideDeck/Resources/Localization/Receiver.en.html']) {
    const html = fs.readFileSync(path, 'utf8').replaceAll('\r\n', '\n');
    assert.match(html, /id="picture"><video.*id="hold" hidden><\/canvas><\/div>/);
    const scripts = [...html.matchAll(/<script>([\s\S]+?)<\/script>/g)].map(m => m[1]);
    assert.equal(scripts.length, 2);
    for (const script of scripts) new vm.Script(script, {filename: path});
    const controls = new Map(), events = new Map(), messages = [];
    const telemetry = {style: {}, hidden: true, innerHTML: ''};
    const style = () => ({setProperty(name, value) { this[name] = value; }});
    const viewport = {style: style(), removeAttribute(name) { assert.equal(name, 'style'); this.style = style(); }};
    const sidebar = {hidden: true, dataset: {hide: 'Hide', show: 'Show'}};
    const view = {width: 800, height: 386, getBoundingClientRect() {
        const css = viewport.style;
        return {left: parseFloat(css.left) || 0, top: parseFloat(css.top) || 0,
                width: parseFloat(css.width) || window.innerWidth, height: parseFloat(css.height) || window.innerHeight};
    }};
    const window = {innerWidth: 800, innerHeight: 386};
    const document = {hidden: false, body: {classList: {toggle() {}}},
        addEventListener(type, handler) { events.set(type, handler); }};
    const touchLayer = {addEventListener(type, handler) { controls.set(type, handler); }, setPointerCapture() {}};
    const fakeSend = message => messages.push(JSON.parse(JSON.stringify(message)));
    const context = vm.createContext({
        $: name => ({'#telemetry': telemetry, '#picture': viewport, '#mapSidebar': sidebar})[name],
        window, document, largeReadout: true, fmt: {width: 800, height: 386}, shown: true,
        useWebCodecs: true, decoder: null, showTouches: false, view, touchLayer,
        wake() {}, clearAudio() {}, ensureAudioPlayback() {}, send: fakeSend,
    });
    const script = scripts[1];
    vm.runInContext(part(script, 'let readoutWindow=', 'function onText(m)')
        + part(script, 'const fingers=new Map()', "$('#full').onclick="), context, {filename: path});
    const call = code => vm.runInContext(code, context);
    const approx = (x, y) => assert.ok(Math.abs(x - y) < 0.001, `${x} ≠ ${y}`);
    context.nav = nav;
    // The handshake advertises capability even if the instrument starts off.
    call("receiveReadout({type:'readout',panels:[]})");
    assert.equal(telemetry.hidden, true);
    assert.equal(call('readoutWindow'), null);
    call('receiveReadout(nav)');
    assert.match(telemetry.innerHTML, /dash navigation/);
    assert.match(telemetry.innerHTML, /428 m/);
    assert.match(telemetry.innerHTML, /Cloudy 27°C/);
    assert.equal(telemetry.hidden, false);
    assert.doesNotMatch(telemetry.innerHTML, /dnavtitle|CarPlay Navigation/);
    assert.match(telemetry.innerHTML, /--sx:16%/);
    assert.equal((telemetry.innerHTML.match(/class="drail/g) || []).length, 4);
    assert.equal(sidebar.hidden, false);
    assert.equal(sidebar.textContent, 'Show');
    const frame = call('picture()'), clip = call('readoutWindow.clip');
    approx(clip.w, 720 * 0.78);
    approx(clip.h, 386 * 0.78);
    approx(frame.w / frame.h, 800 / 386);
    approx(parseFloat(viewport.style['--frame-left']), -80 * 0.78);
    approx(parseFloat(viewport.style['--frame-width']), 800 * 0.78);

    const tap = (x, y) => controls.get('pointerdown')({pointerId: 1, clientX: x, clientY: y, preventDefault() {}});
    tap(40, 180); // blue gauge, not CarPlay
    tap(clip.x0 - 3, clip.y0 + 20); // hidden dock is inside the full frame, but not the visible picture
    tap(400, clip.y0 - 3); // above the picture
    assert.equal(messages.length, 0);
    tap(clip.x0 + clip.w * 0.75, clip.y0 + clip.h * 0.25);
    approx(messages[0].points[0].x, 0.10 + 0.75 * 0.90);
    approx(messages[0].points[0].y, 0.25);
    controls.get('pointermove')({pointerId: 1, clientX: 40, clientY: clip.y0 + clip.h / 2});
    approx(messages.at(-1).points[0].x, 0.10); // dragging cannot enter the dock
    sidebar.onclick();
    assert.deepEqual(messages.at(-1), {type: 'touches', points: []});
    assert.equal(sidebar.textContent, 'Hide');
    approx(parseFloat(viewport.style['--frame-left']), 0);
    approx(call('readoutWindow.clip.w'), 800 * 0.78);
    sidebar.onclick();
    call('receiveReadout({...nav,map:{...nav.map,sidebarOnRight:true}})');
    approx(parseFloat(viewport.style['--frame-left']), 0);
    const right = call('readoutWindow.clip');
    tap(right.x0 + right.w * 0.5, right.y0 + right.h * 0.25);
    approx(messages.at(-1).points[0].x, 0.45);
    call("receiveReadout({type:'dashboard',skin:'race',speed:68,unit:'km/h',stats:nav.stats,secondary:{label:'G force',value:'0.31 g'}})");
    assert.deepEqual(messages.at(-1), {type: 'touches', points: []});
    assert.deepEqual(Object.keys(viewport.style), ['setProperty']);
    assert.equal(sidebar.hidden, true);
    assert.match(telemetry.innerHTML, /G force 0\.31 g/);
    call("receiveReadout({type:'readout',panels:[]})");
    assert.equal(telemetry.hidden, true);

    window.innerWidth = 480; window.innerHeight = 720;
    context.fmt = {width: 480, height: 720}; view.width = 480; view.height = 720;
    call('receiveReadout(nav)');
    assert.match(telemetry.innerHTML, /navigation compact/);
    approx(parseFloat(viewport.style.width), 480 * 0.52);
    approx(parseFloat(viewport.style.top), 720 * 0.32);
    approx(parseFloat(viewport.style['--frame-left']), 0);
    assert.equal(sidebar.hidden, true); // no horizontal dock trim for portrait
    const previous = telemetry.innerHTML;
    document.hidden = true;
    events.get('visibilitychange')();
    assert.deepEqual(messages.at(-1), {type: 'readoutVisibility', visible: false});
    call('receiveReadout({...nav,speed:72})');
    assert.equal(telemetry.innerHTML, previous, 'hidden tab must not redraw');
    call("receiveReadout({type:'readout',panels:[]})");
    document.hidden = false;
    events.get('visibilitychange')();
    assert.deepEqual(messages.at(-1), {type: 'readoutVisibility', visible: true});
    assert.equal(telemetry.hidden, true, 'turning off must clear a hidden viewer after it returns');
    assert.equal(call('readoutWindow'), null);
    call('receiveReadout({...nav,speed:76})');
    assert.match(telemetry.innerHTML, />76<\/div>/);
    console.log(`${path}: navigation feather, dock trim/restore, touch routing and visibility OK`);
}
