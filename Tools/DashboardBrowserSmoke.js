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
    navigationLabel: 'CarPlay Navigation', ticks: ['0', '55', '110', '165', '220'],
    secondary: {label: 'Lean', value: '+12.4°'}, secondaryLevel: 0.2,
    stats: [{label: 'Altitude', value: '428 m'}, null, {label: 'Weather', value: 'Cloudy 27°C'}],
    map: {wide: [0.225, 0.14, 0.55, 0.68], compact: [0.045, 0.32, 0.91, 0.50], minAspect: 1.25},
};

for (const path of ['RideDeck/Services/CarPlayCore/BrowserReceiverPage.swift', 'RideDeck/Resources/Localization/Receiver.en.html']) {
    const html = fs.readFileSync(path, 'utf8').replaceAll('\r\n', '\n');
    assert.match(html, /id="picture"><video.*id="hold" hidden><\/canvas><\/div>/);
    const scripts = [...html.matchAll(/<script>([\s\S]+?)<\/script>/g)].map(m => m[1]);
    assert.equal(scripts.length, 2);
    for (const script of scripts) new vm.Script(script, {filename: path});
    const controls = new Map(), events = new Map(), messages = [];
    const telemetry = {style: {}, hidden: true, innerHTML: ''};
    const viewport = {style: {}, removeAttribute(name) { assert.equal(name, 'style'); this.style = {}; }};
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
        $: name => name === '#telemetry' ? telemetry : viewport,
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
    call('receiveReadout(nav)');
    assert.match(telemetry.innerHTML, /dash navigation/);
    assert.match(telemetry.innerHTML, /428 m/);
    assert.match(telemetry.innerHTML, /Cloudy 27°C/);
    assert.equal(telemetry.hidden, false);
    approx(parseFloat(viewport.style.left), 180);
    approx(parseFloat(viewport.style.width), 440);
    approx(parseFloat(viewport.style.height), 386 * 0.68);

    const tap = (x, y) => controls.get('pointerdown')({pointerId: 1, clientX: x, clientY: y, preventDefault() {}});
    tap(40, 180); // blue gauge, not CarPlay
    tap(400, 58); // top letterbox within the map rectangle
    assert.equal(messages.length, 0);
    const frame = call('picture()');
    approx(frame.w / frame.h, 800 / 386);
    tap(frame.x0 + frame.w * 0.75, frame.y0 + frame.h * 0.25);
    approx(messages[0].points[0].x, 0.75);
    approx(messages[0].points[0].y, 0.25);
    call("receiveReadout({type:'dashboard',skin:'race',speed:68,unit:'km/h',stats:nav.stats,secondary:{label:'G force',value:'0.31 g'}})");
    assert.deepEqual(messages[1], {type: 'touches', points: []});
    assert.deepEqual(viewport.style, {});
    assert.match(telemetry.innerHTML, /G force 0\.31 g/);
    call("receiveReadout({type:'readout',panels:[]})");
    assert.equal(telemetry.hidden, true);

    window.innerWidth = 480; window.innerHeight = 720;
    context.fmt = {width: 480, height: 720}; view.width = 480; view.height = 720;
    call('receiveReadout(nav)');
    assert.match(telemetry.innerHTML, /navigation compact/);
    approx(parseFloat(viewport.style.width), 480 * 0.91);
    approx(parseFloat(viewport.style.top), 720 * 0.32);
    const previous = telemetry.innerHTML;
    document.hidden = true;
    events.get('visibilitychange')();
    assert.deepEqual(messages.at(-1), {type: 'readoutVisibility', visible: false});
    call('receiveReadout({...nav,speed:72})');
    assert.equal(telemetry.innerHTML, previous, 'hidden tab must not redraw');
    document.hidden = false;
    events.get('visibilitychange')();
    assert.deepEqual(messages.at(-1), {type: 'readoutVisibility', visible: true});
    call('receiveReadout({...nav,speed:76})');
    assert.match(telemetry.innerHTML, />76<\/div>/);
    console.log(`${path}: navigation view, fitting, touch routing, custom data and visibility OK`);
}
