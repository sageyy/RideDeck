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
    map: {wide: [0.09, 0.062, 0.82, 0.778], compact: [0.045, 0.32, 0.91, 0.52], minAspect: 1.25,
          wideWing: [0.051, 0.046, 0.174, 0.784], compactWing: [0.045, 0.046, 0.43, 0.254], railReach: 0.215,
          sidebarPercent: 10, sidebarOnRight: false, sideCover: 0.036, sideFeather: 0.145, verticalFeather: 0.09},
};

const sportArt = JSON.parse(fs.readFileSync('RideDeck/Resources/SportCockpit.json', 'utf8'));
const speedScript = fs.readFileSync('RideDeck/Resources/ReceiverSpeed.js', 'utf8');
const sport = {
    type: 'dashboard', skin: 'sport', speed: '0', unit: 'km/h', ratio: 0,
    ticks: ['0','30','60','90','120','150','210','270','330'],
    secondary: {label: 'G force', value: '0.00 g'}, secondaryLevel: 0,
    secondaryTicks: ['0.0','','0.25','','0.50','','0.75','','1.0'],
    stats: [{label: 'Lean', value: '+12.4°'}, {label: 'Top speed', value: '92 km/h'}, {label: 'Time', value: '10:09'}],
    sport: {wideStage: [0,.012,1,.802], compactStage: [0,.024,1,.746], compactMapStage: [0,.024,1,.418],
            footer: [.20,.836,.60,.14], compactFooter: [.055,.792,.89,.158], compactMapFooter: [.055,.824,.89,.15],
            minAspect: 1.25, compactArtHeightPerWidth: .56, compactStageTopBias: .20,
            compactFooterHeightPerWidth: .16, compactFooterGap: .022, footerTileGap: .034, mapFloorEnd: .29,
            mapBackdrop: {sideFeather: .17, verticalFeather: .024, wideClearInset: .355, wideSideLimit: .42}},
};
const sportViewport = {wide: [.06,.074,.88,.683], compact: [.045,.45,.91,.365]};

for (const path of ['RideDeck/Services/CarPlayCore/BrowserReceiverPage.swift', 'RideDeck/Resources/Localization/Receiver.en.html']) {
    const html = fs.readFileSync(path, 'utf8').replaceAll('\r\n', '\n');
    assert.match(html, /id="picture"><video.*id="hold" hidden><\/canvas><\/div>/);
    const scripts = [...html.matchAll(/<script>([\s\S]+?)<\/script>/g)].map(m => m[1]);
    assert.equal(scripts.length, 2);
    scripts[1] = scripts[1].replace('/*speed-display-script*/', speedScript);
    for (const script of scripts) new vm.Script(script, {filename: path});
    const controls = new Map(), events = new Map(), messages = [];
    const telemetry = {style: {}, hidden: true};
    assert.match(html, /id="leanCalibration" role="status"[^>]*hidden/);
    const projection = {};
    let bodyHTML = '', bodyUpdates = 0;
    let now = 0, nextTimer = 0;
    const timers = new Map();
    const advance = (ms) => {
        const end = now + ms;
        for (;;) {
            const pending = [...timers].sort(([, a], [, b]) => a.at - b.at)[0];
            if (!pending || pending[1].at > end) break;
            const [id, {at, callback}] = pending;
            timers.delete(id); now = at; callback();
        }
        now = end;
    };
    const style = () => ({setProperty(name, value) { this[name] = value; }});
    const makeNode = () => ({style: style(), textContent: '', innerHTML: '', attributes: {},
        getAttribute(name) { return this.attributes[name]; }, setAttribute(name, value) { this.attributes[name] = value; }});
    const calibration = makeNode(); calibration.hidden = true;
    projection['#leanCalibration'] = calibration;
    projection['#leanCalibrationText'] = makeNode();
    projection['#leanCalibrationProgress'] = makeNode();
    let nodes = new Map();
    const body = {
        get innerHTML() { return bodyHTML; },
        set innerHTML(value) {
            bodyUpdates++; bodyHTML = value; nodes = new Map();
            for (const attribute of ['data-speed-value', 'data-speed-bar', 'data-speed-arc', 'data-speed-rail',
                                     'data-sport-fill', 'data-sport-tip', 'data-sport-number']) {
                if (value.includes(attribute)) nodes.set(`[${attribute}]`, makeNode());
            }
            const fit = value.match(/data-speed-fit="([^"]+)"/);
            if (fit) nodes.get('[data-speed-value]').setAttribute('data-speed-fit', fit[1]);
        },
        querySelector(selector) { return nodes.get(selector) || null; },
    };
    const classes = new Set();
    const dial = {style: {}, hidden: true, classList: {toggle(name, on) { on ? classes.add(name) : classes.delete(name); }}};
    const marker = {style: {}}, fill = {style: {}};
    const labels = Object.fromEntries(['gTop', 'gBottom', 'gLeft', 'gRight'].map(key => [key, {style: {}, textContent: ''}]));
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
        $: name => ({'#telemetry': telemetry, '#telemetryBody': body, '#picture': viewport, '#mapSidebar': sidebar,
                     '#gravityDial': dial, '#gravityMarker': marker, '#gravityFill': fill})[name] || projection[name] || labels[name.slice(1)],
        window, document, largeReadout: true, fmt: {width: 800, height: 386}, shown: true,
        useWebCodecs: true, decoder: null, showTouches: false, view, touchLayer,
        wake() {}, clearAudio() {}, ensureAudioPlayback() {}, send: fakeSend,
        performance: {now: () => now},
        setTimeout(callback, ms) { timers.set(++nextTimer, {at: now + ms, callback}); return nextTimer; },
        clearTimeout(id) { timers.delete(id); },
    });
    const script = scripts[1].replace('/*sport-artwork*/null', JSON.stringify(sportArt));
    vm.runInContext(part(script, 'let readoutWindow=', 'function ping()')
        + part(script, 'const fingers=new Map()', "$('#full').onclick="), context, {filename: path});
    const call = code => vm.runInContext(code, context);
    const approx = (x, y) => assert.ok(Math.abs(x - y) < 0.001, `${x} ≠ ${y}`);
    const updateCalibration = state => { context.newCalibration = state; call('onText(newCalibration)'); };
    const tapCalibration = (pointerId = 1) => controls.get('pointerdown')({pointerId, clientX: 400, clientY: 160, preventDefault() {}});
    tapCalibration();
    assert.equal(messages.at(-1).points.length, 1);
    updateCalibration({type: 'leanCalibration', active: true, phase: 'upright', text: 'Hold upright', progress: .3});
    assert.equal(calibration.hidden, false);
    assert.equal(messages.at(-1).points.length, 0, 'release held touches when opening the passive calibration');
    assert.equal(projection['#leanCalibrationText'].textContent, 'Hold upright');
    assert.equal(projection['#leanCalibrationProgress'].style.transform, 'scaleX(0.3)');
    const afterRelease = messages.length;
    tapCalibration();
    assert.equal(messages.length, afterRelease, 'calibration cannot forward a tap');
    updateCalibration({type: 'leanCalibration', active: true, phase: 'left', text: 'Lean left', progress: 0, reduceMotion: true});
    assert.equal(calibration.getAttribute('data-waiting'), '1');
    assert.equal(calibration.getAttribute('data-reduce-motion'), '1');
    document.hidden = true; events.get('visibilitychange')();
    assert.equal(calibration.hidden, true);
    updateCalibration({type: 'leanCalibration', active: true, phase: 'finished', text: 'Complete', progress: 1});
    assert.equal(calibration.hidden, true, 'do not animate a hidden viewer');
    document.hidden = false; events.get('visibilitychange')();
    assert.deepEqual(messages.at(-1), {type: 'readoutVisibility', visible: true});
    updateCalibration({type: 'leanCalibration', active: true, phase: 'finished', text: 'Complete', progress: 1});
    assert.equal(calibration.hidden, false);
    updateCalibration({type: 'leanCalibration', active: false});
    assert.equal(calibration.hidden, true);
    tapCalibration();
    assert.equal(messages.at(-1).points.length, 1, 'leave normal CarPlay input intact after calibration');
    call('clearFingers()'); messages.length = 0;
    const transmit = message => { context.newReadout = message; call('receiveReadout(newReadout)'); };
    const motion = (kph, overrides = {}) => ({kph, maximumKPH: 100, unitFactor: 1, stepMS: 1000 / 12,
        durationMS: 200, dropDurationMS: 120, quickDrop: 4, stop: 1, minChange: .5, staleMS: 750, ...overrides});
    const speedPanel = {kind: 'speed', x: .1, y: .1, w: .3, h: .4, visible: true, title: 'Speed', unit: 'km/h', showSpeed: true};
    const panelMessage = (kph, options) => ({type: 'readout', panels: [{...speedPanel, speed: String(kph), ratio: kph / 100}],
        speedMotion: motion(kph, options)});
    const digit = () => nodes.get('[data-speed-value]').textContent;
    const barWidth = () => nodes.get('[data-speed-bar]').style.width;
    transmit(panelMessage(10));
    assert.equal(digit(), '10'); assert.equal(barWidth(), '10.0%'); assert.equal(timers.size, 0);
    const originalMarkup = bodyUpdates;
    transmit(panelMessage(20));
    assert.equal(digit(), '10'); assert.equal(bodyUpdates, originalMarkup, 'only speed nodes should update on speed changes');
    advance(84);
    assert.equal(digit(), '14'); assert.equal(barWidth(), '14.2%');
    transmit(panelMessage(20));
    advance(83);
    assert.equal(digit(), '18'); assert.equal(barWidth(), '18.3%');
    advance(33);
    assert.equal(digit(), '20'); assert.equal(barWidth(), '20.0%'); assert.equal(timers.size, 0);
    transmit(panelMessage(40)); advance(84);
    assert.equal(digit(), '28'); assert.equal(timers.size, 1);
    transmit(panelMessage(16));
    assert.equal(digit(), '16'); assert.equal(timers.size, 0, 'hard braking immediately cancels a pending animation');
    transmit(panelMessage(0)); assert.equal(digit(), '0'); assert.equal(barWidth(), '0.0%');
    transmit(panelMessage(10)); assert.equal(timers.size, 1);
    document.hidden = true; events.get('visibilitychange')();
    assert.equal(timers.size, 0);
    transmit(panelMessage(40)); advance(200);
    assert.equal(digit(), '0', 'hidden viewer must not render');
    document.hidden = false; events.get('visibilitychange')();
    assert.equal(digit(), '40'); assert.equal(timers.size, 0, 'restored viewer shows latest speed without replay');
    advance(751); transmit(panelMessage(60)); assert.equal(digit(), '60', 'stale data must not be interpolated');
    const smooth = {stepMS: 1000 / 24};
    transmit(panelMessage(10, smooth)); transmit(panelMessage(20, smooth)); advance(42);
    assert.equal(digit(), '12'); assert.equal(barWidth(), '12.1%');
    const direct = panelMessage(20); delete direct.speedMotion;
    transmit(direct); assert.match(body.innerHTML, /data-speed-value>20<\/b>/); assert.equal(timers.size, 0);

    for (const skin of ['neon', 'track', 'minimal', 'race', 'navigation']) {
        const dash = (kph) => ({...nav, skin, speed: String(kph), ratio: kph / 100, speedMotion: motion(kph)});
        transmit(dash(10)); transmit(dash(20)); advance(84);
        assert.equal(digit(), '14', `${skin} should animate its speed digits`);
        if (skin === 'race') assert.equal(nodes.get('[data-speed-arc]').style['--p'], '38.3deg');
        else if (skin === 'navigation') approx(parseFloat(nodes.get('[data-speed-rail]').attributes['stroke-dasharray']), .141667);
        else assert.equal(barWidth(), '14.2%');
        advance(116);
        assert.equal(digit(), '20'); assert.equal(timers.size, 0);
    }
    const ticksKPH = [0,30,60,90,120,150,210,270,330];
    const sportMessage = (kph, ratio) => ({...sport, speed: String(kph), ratio,
        speedMotion: motion(kph, {maximumKPH: 330, ticksKPH})});
    const sportNode = name => nodes.get(`[data-sport-${name}]`).innerHTML;
    transmit(sportMessage(0, 0));
    assert.equal(sportNode('fill'), '');
    const zero = sportNode('number');
    transmit(sportMessage(60, .25)); advance(84);
    assert.match(sportNode('fill'), /class="sprogress"/); assert.notEqual(sportNode('number'), zero);
    assert.equal((sportNode('number').match(/class="s-digit"/g)||[]).length, 2);
    // At 25 km/h the first of 8 non-linear divisions (0–30) is 5/6 filled.
    const cursorY = 368 - (368 - 58) * .104;
    assert.match(sportNode('tip'), new RegExp(String(Number(cursorY.toFixed(3))).replace('.', '\\.')));
    transmit({...sportMessage(60, .25), type:'readout',panels:[]});
    assert.equal(timers.size, 0, 'a disabled readout clears its pending animation');
    const instant = (message, epoch = 'speed-1') => ({...message, speedEpoch: epoch, speedMotion: {instant: true}});
    const speedOnly = (speed, ratio, epoch = 'speed-1') => {
        context.speedUpdate = {type: 'readoutSpeed', speedEpoch: epoch, speed, ratio};
        call('onText(speedUpdate)');
    };
    transmit(panelMessage(10)); transmit(panelMessage(20));
    assert.ok(timers.size > 0);
    transmit(instant(panelMessage(20)));
    assert.equal(digit(), '20'); assert.equal(timers.size, 0, 'switching on cancels legacy interpolation');
    const highMarkup = bodyUpdates;
    speedOnly('17', .17);
    assert.equal(digit(), '17'); assert.equal(barWidth(), '17.0%');
    assert.equal(bodyUpdates, highMarkup, 'speed-only delivery must not rebuild panels or video');
    speedOnly('8', .08, 'stale-epoch');
    speedOnly('9', NaN);
    assert.equal(digit(), '17', 'reject stale and invalid speed packets');
    speedOnly('0', 0);
    assert.equal(digit(), '0'); assert.equal(barWidth(), '0.0%'); assert.equal(timers.size, 0);

    const withPeak = instant(panelMessage(68));
    Object.assign(withPeak.panels[0], {showPeak: true, peakLabel: 'Top speed', peak: '68'});
    transmit(withPeak);
    const peakMarkup = bodyUpdates;
    speedOnly('0', 0);
    assert.equal(digit(), '0');
    assert.match(body.innerHTML, /Top speed <b>68<\/b>/, 'the session peak is independent of the current-speed patch');
    assert.equal(bodyUpdates, peakMarkup);

    document.hidden = true; events.get('visibilitychange')();
    assert.deepEqual(messages.at(-1), {type: 'readoutVisibility', visible: false});
    speedOnly('93', .93);
    transmit(instant(panelMessage(95)));
    assert.equal(bodyUpdates, peakMarkup);
    document.hidden = false; events.get('visibilitychange')();
    assert.deepEqual(messages.at(-1), {type: 'readoutVisibility', visible: true});
    assert.equal(digit(), '—', 'resume does not replay hidden or stale speed');
    speedOnly('93', .93);
    assert.equal(digit(), '—', 'wait for a full snapshot after visibility changes');
    transmit(instant(panelMessage(12), 'speed-2'));
    speedOnly('93', .93);
    assert.equal(digit(), '12');
    speedOnly('14', .14, 'speed-2');
    assert.equal(digit(), '14'); assert.equal(timers.size, 0);

    transmit(panelMessage(10));
    speedOnly('93', .93, 'speed-2');
    assert.equal(digit(), '10', 'switching off discards any queued high-sensitivity packet');
    transmit(panelMessage(20)); advance(84);
    assert.equal(digit(), '14', 'the default animation is restored without reconnecting');

    transmit(instant({...nav, speed: '30', ratio: .15}));
    const mapBeforeSpeed = call('readoutWindow');
    const navMarkup = bodyUpdates;
    speedOnly('45', .23);
    assert.equal(digit(), '45'); assert.equal(bodyUpdates, navMarkup);
    assert.equal(call('readoutWindow'), mapBeforeSpeed, 'a speed patch must not move the map');
    approx(parseFloat(nodes.get('[data-speed-rail]').attributes['stroke-dasharray']), .23);

    transmit(instant(sportMessage(60, .25)));
    const sportMarkupCount = bodyUpdates;
    speedOnly('—', 0);
    assert.match(sportNode('number'), />—<\/text>/, 'unavailable speed uses text rather than the sport zero glyph');
    assert.equal(sportNode('fill'), '');
    speedOnly('0', 0);
    assert.match(sportNode('number'), /class="s-digit"/, 'confirmed zero uses the digit artwork');
    assert.equal(bodyUpdates, sportMarkupCount); assert.equal(timers.size, 0);
    transmit({type: 'readout', panels: []});

    messages.length = 0;
    context.nav = nav;
    // The handshake advertises capability even if the instrument starts off.
    call("receiveReadout({type:'readout',panels:[]})");
    assert.equal(telemetry.hidden, true);
    assert.equal(call('readoutWindow'), null);
    call('receiveReadout(nav)');
    assert.match(body.innerHTML, /dash navigation/);
    assert.match(body.innerHTML, /428 m/);
    assert.match(body.innerHTML, /Cloudy 27°C/);
    assert.equal(telemetry.hidden, false);
    assert.doesNotMatch(body.innerHTML, /dnavtitle|CarPlay Navigation/);
    assert.match(body.innerHTML, /--sx:14\.5%;--sy:9%;--side-cover:3\.6%/);
    assert.match(html, /--h-edge:#060a11 var\(--side-cover\),/);
    assert.match(html, /linear-gradient\(to right,var\(--h-edge\)\),linear-gradient\(to left,var\(--h-edge\)\)/);
    assert.match(html, /radial-gradient\(ellipse 66% 80% at center,rgba\(6,10,17,\.14\) 64%/);
    assert.match(html, /#telemetry \.drail\.top\{top:var\(--wing-top\)\}/);
    assert.match(body.innerHTML, /--wing-top:4\.6%;--wing-width:17\.4%;--wing-height:78\.4%/);
    assert.match(body.innerHTML, /--rail-start:22\.5%;--rail-reach:21\.5%/);
    assert.equal((body.innerHTML.match(/class="drail/g) || []).length, 4);
    assert.equal(sidebar.hidden, false);
    assert.equal(sidebar.textContent, 'Show');
    const frame = call('picture()'), clip = call('readoutWindow.clip');
    approx(clip.w, 720 * 0.778);
    approx(clip.h, 386 * 0.778);
    approx(clip.y0, 386 * 0.062);
    assert.ok(386 * 0.046 < clip.y0, 'HUD rail must stay above the fitted picture, even on bright maps');
    approx(frame.w / frame.h, 800 / 386);
    approx(parseFloat(viewport.style['--frame-left']), -80 * 0.778);
    approx(parseFloat(viewport.style['--frame-width']), 800 * 0.778);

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
    approx(call('readoutWindow.clip.w'), 800 * 0.778);
    sidebar.onclick();
    call('receiveReadout({...nav,map:{...nav.map,sidebarOnRight:true}})');
    assert.match(body.innerHTML, /--side-cover:3\.6%/);
    approx(parseFloat(viewport.style['--frame-left']), 0);
    const right = call('readoutWindow.clip');
    tap(right.x0 + right.w * 0.5, right.y0 + right.h * 0.25);
    approx(messages.at(-1).points[0].x, 0.45);
    call("receiveReadout({type:'dashboard',skin:'race',speed:68,unit:'km/h',stats:nav.stats,secondary:{label:'G force',value:'0.31 g'}})");
    assert.deepEqual(messages.at(-1), {type: 'touches', points: []});
    assert.deepEqual(Object.keys(viewport.style), ['setProperty']);
    assert.equal(sidebar.hidden, true);
    assert.match(body.innerHTML, /G force 0\.31 g/);

    context.clock = {label: 'Time', value: '23:59'};
    for (const skin of ['neon', 'race', 'minimal', 'track', 'navigation']) {
        call(`receiveReadout({...nav,skin:'${skin}',stats:[nav.stats[0],null,clock],secondary:clock,secondaryLevel:undefined})`);
        assert.match(body.innerHTML, /<span>Time<\/span><b>23:59<\/b>/);
        if (skin === 'race') assert.match(body.innerHTML, /class="dpeak">Time 23:59/);
        if (skin === 'navigation') assert.match(body.innerHTML, /class="dvalue"[^>]*>23:59<\/div><div class="dlabel">Time/);
    }
    const clockUpdates = bodyUpdates;
    call('receiveReadout(lastReadout)');
    assert.equal(bodyUpdates, clockUpdates, 'an unchanged time readout must not redraw');
    document.hidden = true;
    events.get('visibilitychange')();
    context.nextClock = {...context.clock, value: '00:00'};
    call('receiveReadout({...lastReadout,stats:[nav.stats[0],null,nextClock],secondary:nextClock})');
    assert.equal(bodyUpdates, clockUpdates, 'a hidden time readout must not redraw');
    document.hidden = false;
    events.get('visibilitychange')();
    assert.match(body.innerHTML, /<span>Time<\/span><b>00:00<\/b>/);

    call("receiveReadout({type:'readout',panels:[]})");
    assert.equal(telemetry.hidden, true);

    window.innerWidth = 480; window.innerHeight = 720;
    context.fmt = {width: 480, height: 720}; view.width = 480; view.height = 720;
    call('receiveReadout(nav)');
    assert.match(body.innerHTML, /navigation compact/);
    assert.match(body.innerHTML, /--wing-top:4\.6%;--wing-width:43%;--wing-height:25\.4%/);
    assert.doesNotMatch(body.innerHTML, /class="drail/, 'no transverse rails crossing the portrait map');
    approx(parseFloat(viewport.style.width), 480 * 0.52);
    approx(parseFloat(viewport.style.top), 720 * 0.32);
    approx(parseFloat(viewport.style['--frame-left']), 0);
    assert.equal(sidebar.hidden, true); // no horizontal dock trim for portrait
    const previous = body.innerHTML;
    document.hidden = true;
    events.get('visibilitychange')();
    assert.deepEqual(messages.at(-1), {type: 'readoutVisibility', visible: false});
    call('receiveReadout({...nav,speed:72})');
    assert.equal(body.innerHTML, previous, 'hidden tab must not redraw');
    call("receiveReadout({type:'readout',panels:[]})");
    document.hidden = false;
    events.get('visibilitychange')();
    assert.deepEqual(messages.at(-1), {type: 'readoutVisibility', visible: true});
    assert.equal(telemetry.hidden, true, 'turning off must clear a hidden viewer after it returns');
    assert.equal(call('readoutWindow'), null);
    call('receiveReadout({...nav,speed:76})');
    assert.match(body.innerHTML, />76<\/div>/);
    // Same shape on a second instrument resolution and inside a letterboxed browser.
    window.innerWidth = 1120; window.innerHeight = 600;
    context.fmt = {width: 1024, height: 516}; view.width = 1024; view.height = 516;
    call('receiveReadout(nav)');
    const h = parseFloat(telemetry.style.height), top = parseFloat(telemetry.style.top);
    const newClip = call('readoutWindow.clip');
    approx(newClip.y0, top + h * 0.062);
    approx(newClip.h, h * 0.778);
    assert.ok(top + h * 0.046 < newClip.y0);
    assert.match(body.innerHTML, /--wing-top:4\.6%/);
    call('receiveReadout({...nav,map:{...nav.map,wideWing:[.05,.04,.17,1]}})');
    assert.equal(call('readoutWindow'), null, 'invalid wing geometry cannot leave the player cropped');
    assert.deepEqual(Object.keys(viewport.style), ['setProperty']);
    window.innerWidth = 480; window.innerHeight = 720;
    context.fmt = {width: 480, height: 720}; view.width = 480; view.height = 720;
    assert.match(html, /id="gravityDial" hidden><svg viewBox="0 0 248 248"/);
    assert.match(html, /#gravityDial \.g-number\{[^}]*fill:#ff646c;[^}]*paint-order:stroke fill;[^}]*font:800 20px/);
    assert.match(html, /#gravityMarker\{transition:transform 100ms linear\}/);
    assert.match(html, /prefers-reduced-motion:reduce\)\{#gravityMarker\{transition:none/);
    assert.doesNotMatch(html, /gbar|latRatio|lonRatio/);
    context.g = {kind: 'gravity', visible: true, x: 0.6, y: 0.3, w: 0.3, h: 0.3,
                 gTop: '0.36', gBottom: '0.00', gLeft: '0.24', gRight: '0.00', gFill: 1, gX: -0.24, gY: -0.36};
    call("receiveReadout({type:'readout',panels:[g]})");
    assert.equal(body.innerHTML, ''); // a skin has been replaced, not overlaid
    assert.equal(telemetry.hidden, false);
    assert.equal(dial.hidden, false);
    assert.equal(dial.style.left, '60%');
    assert.equal(dial.style.width, '144px'); // portrait: width-limited
    assert.equal(dial.style.height, dial.style.width);
    assert.equal(fill.style.opacity, '1');
    assert.equal(labels.gTop.textContent, '0.36');
    assert.equal(labels.gLeft.textContent, '0.24');
    assert.equal(marker.style.visibility, 'visible');
    const dotOffset = () => [...marker.style.transform.matchAll(/(-?[\d.]+)px/g)].map(m => Number(m[1]));
    let [x, y] = dotOffset(); approx(x, -0.24 * 55.5); approx(y, -0.36 * 55.5);
    const redraws = bodyUpdates;
    call("receiveReadout({type:'readout',panels:[{...g,gFill:0,gLimit:true,gX:3,gY:4,gTop:'0.00',gBottom:'4.00'}]})");
    assert.equal(bodyUpdates, redraws, 'a G update must not replace the other panels or the dot');
    assert.equal(marker.style.transition, ''); // CSS animates subsequent samples
    assert.equal(fill.style.opacity, '0');
    assert.equal(classes.has('g-warning'), true);
    [x, y] = dotOffset(); approx(x, 55.5 * 0.6); approx(y, 55.5 * 0.8);
    assert.equal(labels.gBottom.textContent, '4.00');
    assert.equal(labels.gLeft.textContent, '0.24');

    window.innerWidth = 800; window.innerHeight = 400; context.fmt = {width: 800, height: 400};
    call('refreshReadout()');
    assert.equal(dial.style.width, '120px'); // landscape: height-limited
    assert.equal(dial.style.height, dial.style.width);
    document.hidden = true;
    events.get('visibilitychange')();
    call("receiveReadout({type:'readout',panels:[{...g,gTop:'—',gBottom:'—',gLeft:'',gRight:'',gX:undefined,gY:undefined}]})");
    assert.equal(marker.style.visibility, 'visible');
    document.hidden = false;
    events.get('visibilitychange')();
    assert.equal(marker.style.visibility, 'hidden');
    assert.equal(labels.gTop.textContent, '—');
    assert.equal(labels.gLeft.textContent, '');
    call('receiveReadout(nav)');
    assert.equal(dial.hidden, true, 'switching to a skin hides the standalone dial');
    call("receiveReadout({type:'readout',panels:[g]})");
    call("receiveReadout({type:'readout',panels:[{...g,visible:false}]})");
    assert.equal(dial.hidden, true);
    assert.equal(telemetry.hidden, true);
    call("receiveReadout({type:'readout',panels:[g]})");
    call("receiveReadout({type:'readout',panels:[]})");
    assert.equal(dial.hidden, true);
    assert.equal(telemetry.hidden, true);
    context.sport = sport;
    context.sportMap = {...nav.map, ...sportViewport, sidebarPercent:0};
    window.innerWidth = 800; window.innerHeight = 386;
    context.fmt = {width: 800, height: 386}; view.width = 800; view.height = 386;
    const paths = cls => [...body.innerHTML.matchAll(new RegExp(`class="${cls}" d="([^"]+)"`, 'g'))]
        .map(([, d]) => d.match(/-?[\d.]+/g).map(Number));
    const progress = () => paths('sprogress');
    const readRect = kind => {
        const position = new RegExp(`class="${kind}" style="left:([\\d.]+)%;top:([\\d.]+)%;width:([\\d.]+)%;height:([\\d.]+)%`);
        const match = body.innerHTML.match(position);
        assert.ok(match, `missing ${kind} geometry`);
        const [x, y, w, h] = match.slice(1).map(n => Number(n) / 100);
        return {x, y, w, h};
    };
    const tileGap = () => Number(body.innerHTML.match(/--tile-gap:([\d.]+)px/)[1]);
    const [artX, artY, artW, artH] = sportArt.viewBox;
    const assertMirrored = ([left, right]) => {
        assert.equal(left.length, right.length);
        for (let i = 0; i < left.length; i += 2) {
            approx(left[i] + right[i], artW);
            assert.equal(left[i + 1], right[i + 1]);
        }
    };
    const [blue, red] = sportArt.wings;
    call('receiveReadout(sport)');
    assert.match(body.innerHTML, /dash sport"/);
    assert.doesNotMatch(body.innerHTML, /class="smap/);
    const mapOffMarkup = body.innerHTML;
    const sportFooter = () => body.innerHTML.slice(body.innerHTML.indexOf('class="sfooter"'));
    const wideFooter = sportFooter();
    assert.match(body.innerHTML, /class="scenter"/);
    assert.equal((body.innerHTML.match(/class="s-facet"/g) || []).length, 6);
    assert.equal((body.innerHTML.match(/class="s-stripe"/g) || []).length, 2);
    const railTypes = ['s-outer-rail', 's-inner-rail'];
    const fullRails = railTypes.map(paths);
    fullRails.forEach(rails => {
        assert.equal(rails.length, 2);
        assertMirrored(rails);
        for (const rail of rails) {
            assert.equal(rail.length, 10);
            assert.equal(rail[1], rail[3], 'roof extension must be level');
            assert.equal(rail[7], rail[9], 'floor extension must be level');
        }
    });
    const [leftX, rightX] = [blue, red].map(w => w.readout[0] + w.readout[2] / 2);
    assert.equal(leftX + rightX, artW);
    assert.deepEqual(blue.readout.slice(1), red.readout.slice(1));
    const scene = readRect('sface'), footer = readRect('sfooter');
    assert.ok(scene.y + scene.h * (blue.roof[1] - artY) / artH < .09, 'the wings use the space near the top');
    assert.ok(scene.y + scene.h < footer.y && footer.y + footer.h < 1);
    approx(footer.x + footer.w / 2, .5);
    assert.ok(footer.w > .55 && footer.h > .12, 'the row is wider and taller');
    assert.ok(tileGap() > 800 * footer.w * .03, 'tiles have a visible gap');
    assert.match(html, /\.sfooter>div\+div\{margin-left:var\(--tile-gap\)\}/);
    const cards = [...body.innerHTML.matchAll(/<div style="clip-path:polygon\(([^)]+)\)[^"]*"><span>/g)];
    assert.equal(new Set(cards.map(([, shape]) => shape)).size, 3, 'every tile has a different outline');
    assert.match(body.innerHTML, /<span>Time<\/span><b>10:09<\/b>/);
    assert.match(body.innerHTML, new RegExp(`viewBox="${sportArt.viewBox.join(' ')}"`));
    assert.match(body.innerHTML, /class="s-digit"[^>]*fill-rule="evenodd"/);
    assert.equal(progress().length, 0, 'a zero reading must not paint any active band');
    const zeroCursors = paths('stip');
    assert.deepEqual(zeroCursors, [blue, red].map(w => [...w.outer[0], ...w.inner[0]]), 'the cursor sits on the zero line');
    assertMirrored(zeroCursors);
    assert.equal(zeroCursors[0][1], zeroCursors[0][3]);
    assert.equal(call('readoutWindow'), null);
    const beforeTap = messages.length;
    tap(400, 180);
    assert.equal(messages.length, beforeTap, 'no touches through the closed map');
    call('receiveReadout({...sport,speed:60,ratio:.25})');
    assert.equal(progress().length, 1, 'only the speed band reacts to a speed change');
    const pace = progress()[0];
    approx(pace[1], blue.outer[0][1]);
    approx(pace[3], .75 * blue.outer[0][1] + .25 * blue.outer[2][1]);
    assert.ok(pace[4] - pace[2] > 39, 'progress occupies the whole width of the folded race band');
    call("receiveReadout({...sport,speed:120,ratio:.5,secondary:{label:'G force',value:'0.50 g'},secondaryLevel:.5})");
    const [leftBand, rightBand] = progress();
    approx(leftBand[3], (blue.outer[0][1] + blue.outer[2][1]) / 2);
    approx(rightBand[3], (red.outer[0][1] + red.outer[2][1]) / 2);
    assert.ok(rightBand[2] - rightBand[4] > 39);
    const cursors = paths('stip');
    assertMirrored(cursors);
    assert.equal(cursors[0][1], cursors[0][3], 'the moving cursor stays level across the band');
    call("receiveReadout({...sport,speed:175,ratio:2,secondaryLevel:-1,ticks:['0','15','30','45','60','75','105','135','165']})");
    assert.equal(progress().length, 1);
    assert.deepEqual(progress()[0].slice(4,6), blue.outer[2]);
    assert.match(body.innerHTML, /class="sprogress"[^>]*Z" fill="url\(#cockpit-fill0\)"/, 'the progress is a filled shape, not a hairline');
    const sportMapCSS = part(html, '#telemetry .smap{', '#telemetry .sfooter{');
    assert.doesNotMatch(sportMapCSS, /radial-gradient|::after/, 'no local shadow around the numbers');
    assert.match(sportMapCSS, /to right,var\(--side-edge\)\) left\/calc\(var\(--fade-left\) \+ 1px\) 100% no-repeat/);
    assert.match(sportMapCSS, /to left,var\(--side-edge\)\) right\/calc\(var\(--fade-right\) \+ 1px\) 100% no-repeat/);
    const verifySportBackdrop = (clip, wide) => {
        const g = sport.sport.mapBackdrop;
        const inset = body.innerHTML.match(/<div class="smap( wide)?" style="([^"]+)"/);
        assert.ok(inset, 'the map blends into the instrument instead of drawing a frame');
        assert.equal(!!inset[1], wide);
        assert.doesNotMatch(body.innerHTML, /snav|cockpit-hole|class="dmap|class="scenter|class="s-facet|class="s-stripe|class="s-shell/);
        assert.ok(body.innerHTML.indexOf('class="smap') < body.innerHTML.indexOf('class="sface"'));
        const styles = Object.fromEntries(inset[2].split(';').map(item => item.split(':')));
        approx(parseFloat(styles.width), clip.w);
        approx(parseFloat(styles.height), clip.h);
        const x = parseFloat(styles.left), w = parseFloat(telemetry.style.width);
        const edge = clip.w * g.sideFeather, reach = w * g.wideClearInset;
        const width = gap => wide ? Math.min(clip.w * g.wideSideLimit, Math.max(edge, reach - gap)) : edge;
        approx(parseFloat(styles['--fade-left']), width(x));
        approx(parseFloat(styles['--fade-right']), width(w - x - clip.w));
        approx(parseFloat(styles['--fade-y']), clip.h * g.verticalFeather);
        assert.ok(!('--cy' in styles), 'the shade does not depend on vertical readout placement');
    };
    call('receiveReadout({...sport,map:sportMap})');
    assert.match(body.innerHTML, /dash sport with-map/);
    assert.equal(sportFooter(), wideFooter);
    const sportClip = call('readoutWindow.clip');
    verifySportBackdrop(sportClip, true);
    approx(sportClip.y0, 386 * sportViewport.wide[1]);
    approx(sportClip.h, 386 * sportViewport.wide[3]);
    approx(sportClip.w, 800 * sportViewport.wide[3]);
    approx(sportClip.x0 + sportClip.w / 2, 400);
    approx(sportClip.w / sportClip.h, 800 / 386);
    const [roof, floor] = [blue.roof, blue.floor].map(([, y]) => 386 * (scene.y + scene.h * (y - artY) / artH));
    assert.ok(Math.abs(sportClip.y0 - roof) < 1 && Math.abs(sportClip.y0 + sportClip.h - floor) < 1);
    assert.ok(sportClip.x0 < 800 * (blue.readout[0] + blue.readout[2]) / artW, 'video extends underneath the wings');
    assert.ok(sportClip.x0 + sportClip.w > 800 * red.readout[0] / artW);
    assert.ok(sportClip.y0 + sportClip.h < 386 * footer.y);
    railTypes.forEach((cls, type) => {
        const rails = paths(cls);
        assertMirrored(rails);
        rails.forEach((rail, side) => {
            const old = fullRails[type][side];
            assert.deepEqual(rail.slice(0, 8), old.slice(0, 8), 'only the decorative tail may change');
            assert.equal(rail[9], old[9], 'the floor stays level');
            approx(rail[8], artW * (side ? 1 - sport.sport.mapFloorEnd : sport.sport.mapFloorEnd));
        });
    });
    assert.equal(sidebar.hidden, true, 'sport defaults to the uncropped source');
    tap(sportClip.x0 - 2, sportClip.y0 + sportClip.h / 2);
    assert.equal(messages.length, beforeTap);
    tap(sportClip.x0 + sportClip.w * .75, sportClip.y0 + sportClip.h * .2);
    approx(messages.at(-1).points[0].x, .75);
    approx(messages.at(-1).points[0].y, .2);
    // A configured dock trim still uses the original full video for normalized touch positions.
    call('receiveReadout({...sport,map:{...sportMap,sidebarPercent:12}})');
    const trimmed = call('readoutWindow.clip');
    verifySportBackdrop(trimmed, true);
    approx(trimmed.h, sportClip.h);
    approx(trimmed.w / trimmed.h, (800 - 96) / 386);
    assert.equal(sidebar.hidden, false);
    tap(trimmed.x0 + trimmed.w * .5, trimmed.y0 + trimmed.h * .3);
    approx(messages.at(-1).points[0].x, .12 + .88 * .5);
    approx(messages.at(-1).points[0].y, .3);
    call('receiveReadout(sport)');
    assert.deepEqual(messages.at(-1), {type: 'touches', points: []});
    assert.equal(call('readoutWindow'), null);
    assert.deepEqual(Object.keys(viewport.style), ['setProperty']);
    assert.equal(body.innerHTML, mapOffMarkup, 'turning off the map restores the same cockpit markup');
    const wideGap = tileGap(), beforeWideResize = bodyUpdates;
    window.innerWidth = 960; context.fmt = {width: 960, height: 386}; view.width = 960;
    call('refreshReadout()');
    assert.equal(bodyUpdates, beforeWideResize + 1, 'a width-only resize must update the sport geometry');
    approx(tileGap() / wideGap, 960 / 800);
    call('refreshReadout()');
    assert.equal(bodyUpdates, beforeWideResize + 1, 'unchanged readouts still reuse the current layout');
    window.innerWidth = 480; window.innerHeight = 720; view.width = 480; view.height = 720;
    context.fmt = {width: 480, height: 720};
    call('receiveReadout({...sport,map:sportMap,ratio:.25,secondaryLevel:.25})');
    assert.match(body.innerHTML, /dash sport with-map compact/);
    const portraitClip = call('readoutWindow.clip');
    verifySportBackdrop(portraitClip, false);
    approx(portraitClip.h, 720 * sportViewport.compact[3]);
    approx(portraitClip.w / portraitClip.h, 480 / 720);
    assert.equal(progress().length, 2);
    const portraitStage = readRect('sface'), portraitFoot = readRect('sfooter');
    approx(portraitStage.h * 720, 480 * sport.sport.compactArtHeightPerWidth);
    assert.ok(portraitStage.y < .045 && (portraitStage.y + portraitStage.h) * 720 < portraitClip.y0);
    assert.ok(portraitClip.y0 + portraitClip.h < portraitFoot.y * 720, 'the map uses the gap but leaves the footer visible');
    railTypes.forEach((cls, i) => assert.deepEqual(paths(cls), fullRails[i], 'portrait has no tails over the map'));
    approx(portraitFoot.h * 720, 480 * sport.sport.compactFooterHeightPerWidth);
    approx(portraitFoot.x + portraitFoot.w / 2, .5);
    const valueFit = body.innerHTML.match(/--value-fit:([\d.]+)"><span>Top speed<\/span><b>92 km\/h<\/b>/);
    assert.ok(valueFit && Number(valueFit[1]) < .18, 'narrow cards fit the entire speed and its unit');
    call('receiveReadout(sport)');
    const noMapStage = readRect('sface'), noMapFoot = readRect('sfooter');
    assert.ok(noMapStage.y < .12, 'avoid vertically centering the cockpit far from the top on tall screens');
    approx(noMapFoot.y - noMapStage.y - noMapStage.h, sport.sport.compactFooterGap);
    assert.ok(noMapFoot.y + noMapFoot.h <= 1);
    window.innerWidth = 600; window.innerHeight = 600; view.width = 600; view.height = 600;
    context.fmt = {width: 600, height: 600};
    call('refreshReadout()');
    const squareStage = readRect('sface'), squareFoot = readRect('sfooter');
    assert.ok(squareStage.y + squareStage.h < squareFoot.y && squareFoot.y + squareFoot.h < 1);
    call('receiveReadout({...sport,map:sportMap})');
    const squareClip = call('readoutWindow.clip');
    verifySportBackdrop(squareClip, false);
    const squareMapStage = readRect('sface'), squareMapFoot = readRect('sfooter');
    assert.ok(squareClip.y0 > (squareMapStage.y + squareMapStage.h) * 600);
    assert.ok(squareClip.y0 + squareClip.h < squareMapFoot.y * 600);
    // Test the real WebSocket and layout handlers together. Decoder callbacks are mocked;
    // decoding is only allowed to time out *after* the server announces a video format.
    call('receiveReadout(null)');
    window.innerWidth = view.width = 800; window.innerHeight = view.height = 386;
    const sockets = [], formats = [], packets = [];
    const video = {videoWidth: 800, videoHeight: 386, getBoundingClientRect: () => view.getBoundingClientRect()};
    const hold = {hidden: true}, label = {textContent: ''}, statusClasses = new Set(), bodyClasses = new Set();
    document.body.classList = {toggle(name, on) { on ? bodyClasses.add(name) : bodyClasses.delete(name); },
        add(name) { bodyClasses.add(name); }, remove(name) { bodyClasses.delete(name); }};
    const configure = (decoder, m) => {
        formats.push(decoder);
        context.setStatus('Decoding video');
        context.armFirstFrameTimer(m);
    };
    Object.assign(context, {
        WebSocket: class {
            constructor() { this.sent = []; this.readyState = 0; sockets.push(this); }
            open() { this.readyState = 1; this.onopen(); }
            send(data) { this.sent.push(JSON.parse(data)); }
            close() { this.readyState = 3; }
            emit(message) { this.onmessage({data: JSON.stringify(message)}); }
            packet() { this.onmessage({data: Uint8Array.of(1, 42).buffer}); }
        },
        ws: null, fmt: null, shown: false, attempt: 0, retryTimer: 0, firstFrameTimer: 0, idleTimer: 0,
        receiverReady: false, clockOffset: null, bestRtt: Infinity, lastKeyRequest: 0, received: 0, audioOffered: false,
        location: {protocol: 'http:', host: 'dashboard.test'}, PAGE_VERSION: 'test', connectionProtocol: 'HTTP',
        nowUs: () => now * 1000, setInterval() {}, video, hold, label,
        statusEl: {classList: {toggle(name, on) { on ? statusClasses.add(name) : statusClasses.delete(name); }}},
        PERF: {}, AudioContextClass: null, canMSE: true, bootMSE(ready) { ready(); },
        teardownMSE() {}, teardownWC() {}, sendDisplay() {}, requestAudio() {}, audioStateChanged() {},
        formatMSE(m) { configure('mse', m); }, configureWC(m) { configure('webcodecs', m); },
        onBinaryMSE() { packets.push('mse'); }, onPacketWC() { packets.push('webcodecs'); },
    });
    vm.runInContext(part(script, 'function setStatus(', '// ---------- optional CarPlay audio ----------')
        + part(script, 'function teardown(){', '// Align telemetry')
        + part(script, 'function onText(m)', '// ---------- WebCodecs ----------'), context, {filename: path});
    const off = {type: 'readout', panels: []};
    for (const decoder of ['mse', 'webcodecs']) {
        context.useWebCodecs = context.canWebCodecs = decoder === 'webcodecs';
        call('boot()');
        const socket = sockets.at(-1), socketCount = sockets.length, formatCount = formats.length;
        socket.open();
        const ready = socket.sent.find(m => m.type === 'ready');
        assert.equal(ready.decoder, decoder);
        socket.emit({type: 'hello', page: 'test', largeReadout: true});
        socket.emit({type: 'status', text: 'Waiting for iPhone CarPlay'});
        socket.emit(off);
        assert.equal(telemetry.hidden, true);
        assert.equal(call('readoutWindow'), null);
        advance(16000); // Longer than the old pre-format timeout.
        assert.equal(label.textContent, 'Waiting for iPhone CarPlay');
        socket.emit(nav);
        assert.ok(call('readoutWindow.clip.w') > 0);
        call('firstFrame()'); // A stale video DOM event must not claim a frame before format.
        assert.equal(context.shown, false);
        socket.emit({type: 'status', text: 'No iPhone control connection yet'});
        advance(30000);
        assert.equal(label.textContent, 'No iPhone control connection yet');
        assert.equal(sockets.length, socketCount);
        assert.equal(socket.readyState, 1);
        assert.ok(socket.sent.every(m => m.type !== 'keyframe' && m.type !== 'error'));

        socket.emit({type: 'status', text: 'Control connected; waiting for video'});
        assert.equal(label.textContent, 'Control connected; waiting for video');
        const format = {type: 'format', page: 'test', width: 800, height: 386, fps: 60, name: 'H.264', decoder};
        socket.emit(format);
        socket.emit({type: 'status', text: 'Late waiting message'});
        assert.equal(label.textContent, 'Decoding video');
        socket.packet(); call('firstFrame()');
        assert.ok(statusClasses.has('ok'));
        const player = decoder === 'mse' ? video : view;
        for (const layout of [nav, off, nav]) {
            socket.emit(layout); socket.packet();
            assert.equal(telemetry.hidden, layout === off);
            assert.equal(call('readoutWindow === null'), layout === off);
            if (layout === off) approx(call('picture().w'), 800);
            assert.equal(player.hidden, false, 'Off and navigation must both keep the active video element visible');
            assert.equal(context.shown, true);
        }
        assert.deepEqual(formats.slice(formatCount), [decoder], 'layout changes must not restart the decoder');
        assert.deepEqual(packets.slice(-4), Array(4).fill(decoder));
        advance(8001);
        assert.equal(sockets.length, socketCount);
        if (decoder === 'mse') {
            assert.ok(bodyClasses.has('idle'));
            socket.onclose(); // Real link loss should still reconnect with the same viewer identity.
            assert.ok(!bodyClasses.has('idle'), 'connection problems must unhide the status badge');
            advance(1000);
            const reconnected = sockets.at(-1);
            assert.notEqual(reconnected, socket);
            reconnected.open();
            assert.equal(reconnected.sent.find(m => m.type === 'ready').viewer, ready.viewer);
            reconnected.emit(format); // Announced format but no decodable frame.
            advance(8000);
            assert.equal(reconnected.readyState, 3);
            assert.ok(reconnected.sent.some(m => m.type === 'error'));
            call('clearTimeout(retryTimer);retryTimer=0');
        }
        call('teardown()');
    }
    console.log(`${path}: browser source wait/reconnect, navigation/sport layouts, touch routing, clock, gravity dial and live/default speed display OK`);
}
