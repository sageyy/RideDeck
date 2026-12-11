import Foundation

/// LAN browser receiver, one page with two decoders.
///
/// - **WebCodecs** (HTTPS secure context): each access unit is decoded as it arrives and drawn to
///   the canvas as soon as it is decoded. When the oldest undecoded frame has waited longer than
///   the performance mode allows, the page drops to the next keyframe and asks the iPhone for one.
///   (A fixed "queue over 2 frames" rule fired constantly on head-unit hardware decoders, which
///   normally hold 3–5 frames, and made HTTPS stutter more than HTTP.) In automatic mode, repeated
///   skips switch this page to MSE for the rest of the browser session. Binary packets: 1 byte (1 = keyframe),
///   8 bytes big-endian arrival time in RideDeck's monotonic µs, then the AVCC/HVCC sample.
/// - **MSE** (HTTP fallback): fMP4 over WebSocket. Binary messages start with one byte:
///   2 = init segment, 1 = keyframe fragment, 0 = dependent fragment. The SourceBuffer is only
///   trimmed up to a keyframe it still holds (removing the only IDR froze H.264), latency is kept
///   down with playbackRate, and stalls or decode errors request a keyframe.
///
/// Touch is sent as the full list of held fingers (`touches`), so pinch and rotate work.
/// Errors and, with `?debug=1`, stats are reported back to the iPhone log.
/// The page reports its pixel size, refresh rate and H.265 support (`display`) so RideDeck can
/// follow the head unit's screen, and `struggling` when playback keeps hitching.
enum BrowserReceiverPage {
    /// Sent with hello/format. An open page from an older app build reloads itself,
    /// because its in-page reconnect would otherwise keep running the old script.
    static var version: String { "1.0.24-" + (CarWithinLanguage.isEnglish ? "en" : "zh") }
    static var html: Data {
        if CarWithinLanguage.isEnglish,
           let url = Bundle.main.url(forResource: "Receiver.en", withExtension: "html"),
           let page = try? String(contentsOf: url, encoding: .utf8) {
            return withReadoutResources(page.replacingOccurrences(of: "\\#(version)", with: version))
        }
        return chineseHTML
    }
    private static let speedScript = Bundle.main.url(forResource: "ReceiverSpeed", withExtension: "js")
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) }
        ?? "const speedDisplay={track(){return false},bind(){},reset(){}};"

    private static func withReadoutResources(_ page: String) -> Data {
        let text = page.replacingOccurrences(of: "/*sport-artwork*/null", with: DashboardSportArtwork.browserJSON)
            .replacingOccurrences(of: "/*speed-display-script*/", with: speedScript)
        return Data(text.utf8)
    }
    private static let chineseHTML = withReadoutResources(#"""
<!doctype html>
<html lang="zh-CN">
<head>
<meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">
<link rel="icon" href="data:,">
<title>RideDeck</title>
<style>
:root{color-scheme:dark}*{box-sizing:border-box}html,body{margin:0;width:100%;height:100%;overflow:hidden;background:#05070b;color:#fff;font-family:-apple-system,BlinkMacSystemFont,"PingFang SC",sans-serif}
main{position:relative;width:100%;height:100%}video,canvas{position:absolute;inset:0;width:100%;height:100%;object-fit:contain;background:#000;pointer-events:none}
#picture{position:absolute;inset:0;overflow:hidden}
#picture>video,#picture>canvas{left:var(--frame-left,0px);width:var(--frame-width,100%)}
#touch{position:absolute;inset:0;touch-action:none;user-select:none;-webkit-user-select:none;-webkit-touch-callout:none}
#startPlayback{position:fixed;z-index:5;top:50%;left:50%;transform:translate(-50%,-50%);background:#0a84ff;font-size:17px;padding:12px 20px}
#top{position:fixed;z-index:3;left:16px;right:16px;top:14px;left:max(16px,env(safe-area-inset-left));right:max(16px,env(safe-area-inset-right));top:max(14px,env(safe-area-inset-top));display:flex;justify-content:space-between;align-items:flex-start;gap:10px;pointer-events:none}
.badge{padding:9px 13px;border-radius:14px;background:rgba(18,24,36,.82);backdrop-filter:blur(16px);-webkit-backdrop-filter:blur(16px);font-size:14px}.dot{display:inline-block;width:8px;height:8px;border-radius:50%;background:#ff9f0a;margin-right:8px}.ok .dot{background:#30d158}.bad .dot{background:#ff453a}
.toolbar{display:flex;flex-direction:column;align-items:flex-end;gap:8px}.actions{display:flex;gap:8px;align-items:center;justify-content:flex-end;flex-wrap:wrap}.actions>*{white-space:nowrap}button,a.chip{pointer-events:auto;border:0;border-radius:13px;padding:9px 13px;background:rgba(18,24,36,.82);color:#fff;font:inherit;font-size:14px;backdrop-filter:blur(16px);-webkit-backdrop-filter:blur(16px);cursor:pointer;text-decoration:none}
#stats{position:fixed;z-index:3;left:max(16px,env(safe-area-inset-left));top:calc(max(14px,env(safe-area-inset-top)) + 46px);font:12px/1.5 ui-monospace,Menlo,monospace;color:#d1d1d6;white-space:pre}
.tp{position:fixed;z-index:4;width:44px;height:44px;margin:-22px 0 0 -22px;border-radius:50%;border:3px solid rgba(255,255,255,.9);background:rgba(10,132,255,.35);pointer-events:none}
#status,#fast,#statsButton,#full,#mapSidebar{transition:opacity .3s,visibility .3s}
.idle #top:not(:focus-within) :is(#status,#fast,#statsButton,#full,#mapSidebar){opacity:0;visibility:hidden}
.fullscreen :is(#status.ok,.actions,#stats){display:none}
.fullscreen #top{justify-content:flex-end}
#telemetry{position:fixed;left:0;top:0;width:100%;height:100%;z-index:4;pointer-events:none;font-variant-numeric:tabular-nums;text-shadow:0 2px 8px rgba(0,0,0,.7)}
.tpanel{position:absolute;--accent:#22d3ee;--u:14px;background:rgba(8,12,18,.72);border:1px solid var(--accent);border-radius:calc(var(--u) * .09);padding:calc(var(--u) * .05) calc(var(--u) * .07);backdrop-filter:blur(16px);-webkit-backdrop-filter:blur(16px);box-shadow:0 0 12px -2px var(--accent);color:#e2f4f8;overflow:hidden}
.tpanel.warn{--accent:#fbbf24}.tpanel.danger{--accent:#ef4444}
.tpanel .tt{font-size:calc(var(--u) * .075);letter-spacing:.08em;color:#8fb3bf;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.tpanel .tt::before{content:'';display:inline-block;width:.55em;height:.55em;margin-right:.45em;border-radius:50%;background:var(--accent);box-shadow:0 0 .5em var(--accent)}
.tpanel .row{display:flex;align-items:baseline;gap:calc(var(--u) * .03);margin-top:calc(var(--u) * .05);white-space:nowrap}
.tpanel .speedval{font:800 calc(var(--u) * .40)/1 ui-monospace,Menlo,monospace;color:var(--accent)}
.tpanel .unit{font-size:calc(var(--u) * .11);color:#aeb5c0}
.tpanel .bar{height:calc(var(--u) * .065);margin-top:calc(var(--u) * .06);border-radius:999px;background:rgba(255,255,255,.1);overflow:hidden}
.tpanel .bar i{display:block;height:100%;border-radius:999px;background:var(--accent)}
.tpanel .bar i.danger{background:#ef4444}
.tpanel .smeta{display:flex;justify-content:space-between;gap:calc(var(--u) * .05);margin-top:calc(var(--u) * .06);font-size:calc(var(--u) * .085);color:#aeb5c0;white-space:nowrap}
.tpanel .smeta b,.tpanel .bmeta b{color:#fff;font-weight:700}
.tpanel .leanrow{display:grid;grid-template-columns:1fr auto 1fr;align-items:center;column-gap:calc(var(--u) * .05);margin-top:calc(var(--u) * .03);white-space:nowrap}
.tpanel .leanval{font:800 calc(var(--u) * .30)/1 ui-monospace,Menlo,monospace;color:var(--accent);text-align:center}
.tpanel .lean-dir{font-size:calc(var(--u) * .16);font-weight:700;color:rgba(255,255,255,.42);white-space:nowrap}
.tpanel .lean-dir.right{text-align:right}
.tpanel .lean-dir.on{color:var(--accent)}
.tpanel .cvalue{font-size:calc(var(--u) * .19);font-weight:700;color:var(--accent);white-space:nowrap}
.tpanel .lean-scale{position:relative;height:calc(var(--u) * .045);margin-top:calc(var(--u) * .12);border-radius:999px;background:rgba(255,255,255,.1)}
.tpanel .lean-mid{position:absolute;left:50%;top:-20%;bottom:-20%;width:1px;background:rgba(255,255,255,.35)}
.tpanel .lean-ball{position:absolute;top:50%;width:calc(var(--u) * .09);height:calc(var(--u) * .09);margin:calc(var(--u) * -.045) 0 0 calc(var(--u) * -.045);border-radius:50%;background:var(--accent);box-shadow:0 0 .6em var(--accent)}
.tpanel .lean-ticks{display:flex;justify-content:space-between;margin-top:calc(var(--u) * .03);font-size:calc(var(--u) * .07);color:#8fb3bf}
#gravityDial{position:absolute;pointer-events:none}
#gravityDial svg{display:block;width:100%;height:100%;text-shadow:none;--g-rim:rgba(34,211,238,.28);--g-grid:rgba(160,210,225,.16);--g-axis:rgba(34,211,238,.16);--g-glow:rgba(34,211,238,.29)}
#gravityDial.g-warning svg{--g-rim:rgba(239,68,68,.60);--g-grid:rgba(239,68,68,.38);--g-axis:rgba(239,68,68,.46);--g-glow:rgba(239,68,68,.29)}
#gravityDial .g-rim{stroke:var(--g-rim);stroke-width:1.55;filter:drop-shadow(0 0 5px var(--g-glow))}
#gravityDial .g-grid{stroke:var(--g-grid)}
#gravityDial .g-axis{stroke:var(--g-axis)}
#gravityDial .g-number{fill:#ff646c;stroke:rgba(0,0,0,.85);stroke-width:1.4px;paint-order:stroke fill;font:800 20px ui-monospace,Menlo,monospace}
#gravityMarker{transition:transform 100ms linear}
@media (prefers-reduced-motion:reduce){#gravityMarker{transition:none}}
.tpanel .batt{display:inline-block;width:calc(var(--u) * .34);height:calc(var(--u) * .16);border:2px solid var(--accent);border-radius:calc(var(--u) * .04);position:relative;vertical-align:middle;margin-right:calc(var(--u) * .04);align-self:center}
.tpanel .batt::after{content:'';position:absolute;right:calc(var(--u) * -.035);top:25%;width:calc(var(--u) * .02);height:50%;background:var(--accent);border-radius:0 2px 2px 0}
.tpanel .batt i{position:absolute;left:2px;top:2px;bottom:2px;background:var(--accent);border-radius:2px}
.tpanel .socval{font:800 calc(var(--u) * .34)/1 ui-monospace,Menlo,monospace;color:#fff}
.tpanel.warn .socval,.tpanel.danger .socval{color:var(--accent)}
.tpanel .bmeta{display:flex;justify-content:space-between;gap:calc(var(--u) * .05);margin-top:calc(var(--u) * .05);font-size:calc(var(--u) * .085);color:#aeb5c0;white-space:nowrap}
#telemetry .dash{position:absolute;inset:0;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:calc(var(--u) * .02);background:#05070b;color:#e8feff;text-shadow:none;overflow:hidden}
#telemetry .dash::before{content:'';position:absolute;inset:0;background:radial-gradient(circle at 50% 50%,rgba(34,211,238,.16),transparent 62%);pointer-events:none}
#telemetry .dspeed{position:relative;display:flex;align-items:baseline;gap:calc(var(--u) * .015);font:800 calc(var(--u) * .40)/1 ui-monospace,Menlo,monospace;font-variant-numeric:tabular-nums}
#telemetry .dunit{font-size:calc(var(--u) * .07);font-weight:600;opacity:.85}
#telemetry .dbar{position:relative;width:60%;height:calc(var(--u) * .018);border-radius:999px;overflow:hidden}
#telemetry .dbar i{display:block;height:100%;border-radius:999px}
#telemetry .dbar i.danger{background:#ef4444!important}
#telemetry .dstats{position:relative;display:flex;gap:calc(var(--u) * .09);margin-top:calc(var(--u) * .02)}
#telemetry .dstats>div{display:flex;flex-direction:column;align-items:center;gap:calc(var(--u) * .006)}
#telemetry .dstats span{font-size:calc(var(--u) * .042);opacity:.75}
#telemetry .dstats b{font-size:calc(var(--u) * .068);font-weight:700}
#telemetry .dpeak{position:relative;font-size:calc(var(--u) * .042);opacity:.72}
#telemetry .dash.neon{background:#04070b;color:#eafdff}
#telemetry .dash.neon .dspeed{color:#eafdff;text-shadow:0 0 calc(var(--u) * .05) rgba(34,211,238,.9)}
#telemetry .dash.neon .dunit,#telemetry .dash.neon .dstats span{color:#7fa6b2}
#telemetry .dash.neon .dbar{background:rgba(255,255,255,.12)}
#telemetry .dash.neon .dbar i{background:#22d3ee}
#telemetry .dash.minimal{background:#f3f5f8;color:#111827}
#telemetry .dash.minimal .dspeed{color:#111827}
#telemetry .dash.minimal .dunit,#telemetry .dash.minimal .dstats span{color:#6b7280}
#telemetry .dash.minimal .dbar{background:rgba(17,24,39,.12)}
#telemetry .dash.minimal .dbar i{background:#111827}
#telemetry .dash.track{background:#0b0603;color:#fff6e6}
#telemetry .dash.track .dspeed{color:#fff6e6;text-shadow:0 0 calc(var(--u) * .05) rgba(245,158,11,.85)}
#telemetry .dash.track .dunit,#telemetry .dash.track .dstats span{color:#b89a6f}
#telemetry .dash.track .dbar{background:rgba(255,255,255,.12)}
#telemetry .dash.track .dbar i{background:#f59e0b}
#telemetry .dash.race{background:#0b0507;color:#fff}
#telemetry .dash.race .dspeed{color:#fff;font-size:calc(var(--u) * .30)}
#telemetry .dash.race .dunit,#telemetry .dash.race .dstats span{color:#c39a9a}
#telemetry .dash.race .ddial{position:relative;width:calc(var(--u) * .56);height:calc(var(--u) * .56);border-radius:50%;display:flex;flex-direction:column;align-items:center;justify-content:center;background:conic-gradient(#ef4444 0 var(--p),rgba(255,255,255,.12) var(--p) 100%)}
#telemetry .dash.race .ddial::before{content:'';position:absolute;inset:calc(var(--u) * .05);border-radius:50%;background:#0b0507}
#telemetry .dash.minimal::before{background:none}
#telemetry .dash.race::before{background:radial-gradient(circle at 50% 50%,rgba(239,68,68,.16),transparent 62%)}
#telemetry .dash.track::before{background:radial-gradient(circle at 50% 50%,rgba(245,158,11,.18),transparent 62%)}
#telemetry .dash.race .ddial>*{position:relative}
[hidden]{display:none!important}
/* Red/blue instrument frame, with a transparent window over the existing player. */
#telemetry .dash.navigation{display:block;background:transparent;color:#fff}
#telemetry .dash.navigation::before{content:none}
.navigation-on #top,.navigation-on #stats{z-index:5}
.navigation-on{background:#060a11}
/* Feather stops match DashboardMapLayout. One matte over the existing video. */
#telemetry .dmap{position:absolute;
 --side-ramp:calc(var(--sx) - var(--side-cover));
 --h-edge:#060a11 var(--side-cover),
 rgba(6,10,17,.96) calc(var(--side-cover) + var(--side-ramp) * .09),
 rgba(6,10,17,.68) calc(var(--side-cover) + var(--side-ramp) * .26),
 rgba(6,10,17,.28) calc(var(--side-cover) + var(--side-ramp) * .55),
 rgba(6,10,17,.065) calc(var(--side-cover) + var(--side-ramp) * .84),rgba(6,10,17,0) var(--sx);
 --v-edge:#060a11,rgba(6,10,17,.80) calc(var(--sy) * .15),rgba(6,10,17,.35) calc(var(--sy) * .45),rgba(6,10,17,.075) calc(var(--sy) * .75),rgba(6,10,17,0) var(--sy);
 background:linear-gradient(to right,var(--h-edge)),linear-gradient(to left,var(--h-edge)),
 linear-gradient(to bottom,var(--v-edge)),linear-gradient(to top,var(--v-edge)),
 radial-gradient(ellipse 66% 80% at center,rgba(6,10,17,.14) 64%,rgba(6,10,17,.35) 87%,rgba(6,10,17,.58) 100%)}
#telemetry .drail{position:absolute;left:var(--rail-start);width:var(--rail-reach);height:max(1px,calc(var(--u) * .006));transform:translateY(-50%);--flow:to right;--start:#50a9ff;--glow:rgba(80,169,255,.20);background:linear-gradient(var(--flow),var(--start),transparent)}
#telemetry .drail::before{content:'';position:absolute;inset:-2px 0;background:linear-gradient(var(--flow),var(--glow),transparent)}
#telemetry .drail.right{left:auto;right:var(--rail-start);--flow:to left}
#telemetry .drail.right,#telemetry .drail.danger{--start:#ff3d50;--glow:rgba(255,61,80,.20)}
#telemetry .drail.top{top:var(--wing-top)}#telemetry .drail.bottom{top:calc(var(--wing-top) + var(--wing-height))}
#telemetry .navigation.compact .drail{display:none}
#telemetry .dwing{position:absolute;top:var(--wing-top);width:var(--wing-width);height:var(--wing-height);--wing:#50a9ff}
#telemetry .dwing.left{left:var(--wing-side)}#telemetry .dwing.right{right:var(--wing-side);--wing:#ff3d50}
#telemetry .dwing.danger{--wing:#ff3d50}
#telemetry .dwing svg{position:absolute;inset:0;width:100%;height:100%;overflow:visible;color:var(--wing)}
#telemetry .dwing.right svg{transform:scaleX(-1)}
#telemetry .dwing .dvalue,#telemetry .dwing .dlabel{position:absolute;left:15%;width:70%;display:grid;place-items:center;line-height:1;white-space:nowrap;text-shadow:0 1px 3px #060a11,0 0 .20em rgba(6,10,17,.85)}
#telemetry .dwing .dvalue{top:36%;height:24%;font-family:ui-monospace,Menlo,monospace;font-weight:800}
#telemetry .dwing .dlabel{top:60%;height:22%;font-size:calc(var(--u) * .037);color:var(--wing)}
#telemetry .dwing .dtick{position:absolute;transform:translate(-100%,-50%);margin-left:-4px;color:var(--wing);font-size:calc(var(--u) * .031);white-space:nowrap}
#telemetry .dash.navigation .dstats{position:absolute;left:5.5%;width:89%;top:86.4%;height:10.9%;margin:0;gap:5px}
#telemetry .dash.navigation .dstats>div{flex:1;min-width:0;justify-content:center;background:#111e30;clip-path:polygon(7% 0,100% 0,93% 100%,0 100%)}
#telemetry .dash.navigation .dstats>div:last-child{background:#241322}
#telemetry .dash.navigation .dstats span{font-size:calc(var(--u) * .031);color:#a3bad3}
#telemetry .dash.navigation .dstats b{max-width:94%;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;font-size:calc(var(--u) * .056);line-height:1.04}
#telemetry .dash.navigation.compact .dvalue{top:10%;height:55%}
#telemetry .dash.navigation.compact .dlabel{top:65%}
/* Sport cockpit uses the same vector contours as the instrument renderer. */
#telemetry .dash.sport{display:block;background:#060a11;color:#f4f8ff}
#telemetry .dash.sport.with-map{background:transparent}
#telemetry .dash.sport::before{content:none}
#telemetry .sface,#telemetry .sfooter{position:absolute}
#telemetry .sface{overflow:hidden}
/* Sport uses the live map as the face. Fade into the receiver background, without a rim. */
#telemetry .smap{position:absolute}
/* A pixel of overlap prevents a light seam at fractional video coordinates. */
#telemetry .smap::before{content:'';position:absolute;inset:-1px;
 --edge:#060a11 1.5px,rgba(6,10,17,.79) 22%,rgba(6,10,17,.31) 57%,rgba(6,10,17,0);
 --side-edge:var(--edge);
 background:linear-gradient(to right,var(--side-edge)) left/calc(var(--fade-left) + 1px) 100% no-repeat,
 linear-gradient(to left,var(--side-edge)) right/calc(var(--fade-right) + 1px) 100% no-repeat,
 linear-gradient(to bottom,var(--edge)) top/100% calc(var(--fade-y) + 1px) no-repeat,
 linear-gradient(to top,var(--edge)) bottom/100% calc(var(--fade-y) + 1px) no-repeat}
/* Both wide side bands are full-height; only opacity along x changes. */
#telemetry .smap.wide::before{
 --side-edge:#060a11 1.5px,rgba(6,10,17,.97) 35%,rgba(6,10,17,.88) 65%,rgba(6,10,17,.56) 83%,rgba(6,10,17,0)}
#telemetry .sfooter{display:flex;align-items:stretch;margin:0}
#telemetry .sfooter>div{flex:1;min-width:0;position:relative;--accent:#64caff;background:linear-gradient(#184671,#10243d)}
#telemetry .sfooter>div+div{margin-left:var(--tile-gap)}
#telemetry .sfooter>div:nth-child(2){--accent:#c4d7ed;background:linear-gradient(#364864,#1a263b)}
#telemetry .sfooter>div:nth-child(3){--accent:#ff6875;background:linear-gradient(#672737,#311620)}
#telemetry .sfooter>div::before{content:"";position:absolute;top:4.8%;left:30%;right:30%;height:max(1px,calc(var(--foot) * .04));border-radius:99px;background:var(--accent)}
#telemetry .sfooter b,#telemetry .sfooter span{position:absolute;left:13%;width:74%;text-align:center;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
#telemetry .sfooter span{top:14%;line-height:calc(var(--foot) * .29);font-size:min(calc(var(--foot) * .27),calc(var(--column) * var(--label-fit,.148)));font-weight:600;color:#b6d1eb}
#telemetry .sfooter b{top:42%;line-height:calc(var(--foot) * .53);font-size:min(calc(var(--foot) * .46),calc(var(--column) * var(--value-fit,.229)));font-weight:850;font-variant-numeric:tabular-nums}
#leanCalibration{position:fixed;inset:0;z-index:9;display:grid;place-items:center;padding:5vmin;background:rgba(0,0,0,.50);touch-action:none}
#leanCalibration[hidden]{display:none}
.lean-card{width:min(88vw,780px);padding:clamp(14px,4vmin,34px);border-radius:clamp(14px,4vmin,28px);border:1px solid rgba(255,255,255,.34);background:rgba(18,24,36,.94);box-shadow:0 6px 24px rgba(0,0,0,.25),inset 0 1px 0 rgba(255,255,255,.18);text-align:center;color:#fff;font-size:clamp(18px,5.5vmin,44px);font-weight:700;line-height:1.25}
.lean-track{height:max(4px,1.2vmin);margin-top:3vmin;border-radius:99px;background:#495568;overflow:hidden}
#leanCalibrationProgress{display:block;width:100%;height:100%;border-radius:inherit;background:#ffaf80;transform:scaleX(0);transform-origin:left;transition:transform .12s linear}
#leanCalibration[data-phase="finished"] #leanCalibrationProgress{background:#70dba6}
#leanCalibration[data-phase="failed"] .lean-card{border-color:#ff8991}
#leanCalibration[data-waiting="1"] #leanCalibrationProgress{animation:leanSweep 1.5s ease-in-out infinite alternate}
#leanCalibration[data-reduce-motion="1"] #leanCalibrationProgress{animation:none;transition:none}
@keyframes leanSweep{from{transform:translateX(0) scaleX(.18)}to{transform:translateX(82%) scaleX(.18)}}
@media (prefers-reduced-motion:reduce){#leanCalibration #leanCalibrationProgress{animation:none;transition:none}}
</style>
</head>
<body><main><div id="picture"><video id="video" muted autoplay playsinline disablepictureinpicture disableremoteplayback></video><canvas id="view" hidden></canvas><canvas id="hold" hidden></canvas></div><div id="touch"></div></main>
<div id="top"><div id="status" class="badge"><span class="dot"></span><span>正在连接 RideDeck…</span></div><div class="toolbar"><a href="https://github.com/sageyy/RideDeck" target="_blank" rel="noopener" class="badge" title="源代码">源码</a>
  <div class="actions"><a id="fast" class="chip" hidden>配置 HTTPS</a><button id="statsButton">统计</button><button id="full">全屏</button></div>
  <button id="mapSidebar" hidden data-show="显示侧栏" data-hide="隐藏侧栏">显示侧栏</button>
  <button id="enableAudio" hidden>开启声音</button>
</div></div>
<div id="stats" class="badge" hidden></div>
<div id="telemetry" hidden>
<div id="telemetryBody"></div>
<div id="gravityDial" hidden><svg viewBox="0 0 248 248" aria-hidden="true">
 <defs><radialGradient id="gravityGlow"><stop offset="0" stop-color='#fff' stop-opacity=".86"/><stop offset=".36" stop-color='#fff' stop-opacity=".30"/><stop offset="1" stop-color='#fff' stop-opacity="0"/></radialGradient></defs>
 <circle id="gravityFill" cx="124" cy="124" r="61" fill='#041014'/>
 <g fill="none">
  <circle class="g-rim" cx="124" cy="124" r="61"/>
  <circle class="g-grid" cx="124" cy="124" r="30.5"/><circle class="g-grid" cx="124" cy="124" r="45.75"/>
  <path class="g-axis" d="M57 124H191M124 57V191"/>
 </g>
 <g class="g-number" dominant-baseline="central">
  <text id="gTop" x="124" y="44" text-anchor="middle"></text><text id="gBottom" x="124" y="204" text-anchor="middle"></text>
  <text id="gLeft" x="54" y="124" text-anchor="end"></text><text id="gRight" x="194" y="124"></text>
 </g>
 <g id="gravityMarker" visibility="hidden"><circle cx="124" cy="124" r="19" fill="url(#gravityGlow)"/><circle cx="124" cy="124" r="5.5" fill='#fff'/></g>
</svg></div>
</div>
<div id="leanCalibration" role="status" aria-live="polite" hidden><div class="lean-card">
<span id="leanCalibrationText"></span><div class="lean-track" aria-hidden="true"><i id="leanCalibrationProgress"></i></div>
</div></div>
<button id="startPlayback" hidden>开始播放</button>
<script>
/* This early check uses ES5 so even a restricted WebView can explain why playback cannot start. */
(function () {
  var label = document.getElementById('status').getElementsByTagName('span')[1];
  window.setTimeout(function () {
    if (!window.rideDeckPlayerBooted) {
      label.textContent = '播放器未能启动。请更新车机浏览器或 Android System WebView，再打开本页。';
      document.getElementById('status').className = 'badge bad';
    }
  }, 1500);
}());
</script>
<script>
'use strict';
const PAGE_VERSION='\#(version)';
const connectionProtocol=location.protocol==='https:'?'HTTPS':'HTTP';
const $=s=>document.querySelector(s);
const video=$('#video'),view=$('#view'),hold=$('#hold'),touchLayer=$('#touch'),statusEl=$('#status'),label=statusEl.querySelector('span:last-child'),statsEl=$('#stats'),fastLink=$('#fast');
const MS=(/iPhone|iPad|iPod/.test(navigator.userAgent)&&window.ManagedMediaSource)||window.MediaSource||window.ManagedMediaSource;
const managedMSE=!!MS&&MS===window.ManagedMediaSource;
const startPlayback=$('#startPlayback'),enableAudio=$('#enableAudio');
function preference(storage,key,value){
 try{const store=window[storage];if(value===undefined)return store.getItem(key);store.setItem(key,value)}catch(e){}
 return null
}
const canMSE=!!MS&&typeof MS.isTypeSupported==='function';
const canWebCodecs=window.isSecureContext&&typeof VideoDecoder==='function'&&typeof VideoDecoder.isConfigSupported==='function'&&typeof EncodedVideoChunk==='function';
// ?mse=1 forces the compatibility decoder (troubleshooting).
// Automatic mode remembers, for this browser session, that WebCodecs kept hitching here.
let useWebCodecs=canWebCodecs&&!/[?&]mse=1/.test(location.search)&&preference('sessionStorage','carwithin.mse')!=='1';
// Performance modes (set on the iPhone): how long a frame may wait for the decoder before the page
// skips to the next keyframe, and how far MSE may lag before it speeds up or jumps.
const PERF={
 auto:{lagMs:250,queue:12,fast:0.3,faster:0.8,jump:2},
 quality:{lagMs:700,queue:40,fast:0.8,faster:1.6,jump:4},
 speed:{lagMs:100,queue:5,fast:0.15,faster:0.4,jump:1}
};
let perfMode='auto',P=PERF.auto,showTouches=false,largeReadout=false;
// Hitches: skips to a keyframe or stall recoveries, newest last (ms timestamps).
let hitches=[],lastStruggle=0;
function hitch(reason){
 const now=performance.now();hitches.push(now);hitches=hitches.filter(t=>now-t<30000);
 if(useWebCodecs&&fmt&&perfMode==='auto'&&hitches.filter(t=>now-t<10000).length>=4&&
    tryMSE(fmt,'低延迟播放反复跳帧（'+reason+'）')){
  preference('sessionStorage','carwithin.mse','1');hitches=[];return}
 if(hitches.length>=5&&now-lastStruggle>60000){lastStruggle=now;send({type:'struggling',reason,count:hitches.length,decoder:useWebCodecs?'webcodecs':'mse'})}
}
const debug=/[?&]debug=1/.test(location.search);let debugTick=0,received=0;
let ws=null,fmt=null,shown=false,receiverReady=false,attempt=0,retryTimer=0,firstFrameTimer=0,lastKeyRequest=0,idleTimer=0,bytesIn=0;
// Clock sync with RideDeck (µs): offset = server − client, best of the lowest-RTT samples.
let clockOffset=null,bestRtt=Infinity,bestAt=0,latencies=[];
const nowUs=()=>performance.now()*1000;
function setStatus(text,state=''){label.textContent=text;statusEl.classList.toggle('ok',state==='ok');statusEl.classList.toggle('bad',state==='bad');if(state!=='ok')document.body.classList.remove('idle')}
function send(o){if(ws&&ws.readyState===1)ws.send(JSON.stringify(o))}
function report(type,text){send({type,text:String(text).slice(0,300)})}
// At most one request a second: every forced IDR is ~10× a normal frame, so asking faster than
// the decoder recovers floods it with keyframes. RideDeck itself resends until one arrives.
function askKey(reason){const now=performance.now();if(now-lastKeyRequest<1000)return;lastKeyRequest=now;send({type:'keyframe',reason})}
function wake(){document.body.classList.remove('idle');clearTimeout(idleTimer);idleTimer=setTimeout(()=>{if(shown)document.body.classList.add('idle')},3000)}
function holdFrame(){try{if(!useWebCodecs&&video.readyState>=2&&video.videoWidth){hold.width=video.videoWidth;hold.height=video.videoHeight;hold.getContext('2d').drawImage(video,0,0);hold.hidden=false}}catch(e){}}

// ---------- optional CarPlay audio ----------
const AudioContextClass=window.AudioContext||window.webkitAudioContext;
const mseAudioClock=new Map(),activeAudio=new Set(),audioSchedule=new Map();
let audioContext=null,audioOffered=false,audioPackets=[],videoStamp=null,videoStampAt=0;
let audioGestureTimer=0;
function audioPlaying(){return audioOffered&&audioContext&&audioContext.state==='running'}
function canStartAudio(){return audioOffered&&shown&&(useWebCodecs||!video.paused)&&!document.hidden}
let audioDropped=0;
function requestAudio(){if(receiverReady)send({type:'audio',enabled:canStartAudio()&&audioPlaying()})}
function clearAudio(){
 audioPackets=[];audioSchedule.clear();audioDropped=0;videoStamp=null;mseAudioClock.clear();
 for(const source of activeAudio){try{source.stop()}catch(e){}}
 activeAudio.clear();
}
function audioStateChanged(){
 clearTimeout(audioGestureTimer);audioGestureTimer=0;
 requestAudio();
 if(!canStartAudio()||!audioContext||audioPlaying()){
  enableAudio.hidden=true;
 }else if(enableAudio.hidden){
  // resume() can stay pending until the browser receives a user gesture.
  audioGestureTimer=setTimeout(()=>{enableAudio.hidden=!canStartAudio()||audioPlaying()},300);
 }
}
function ensureAudioPlayback(fromGesture=false){
 if(!canStartAudio()||!AudioContextClass){audioStateChanged();return}
 try{
  if(!audioContext){
   audioContext=new AudioContextClass();
   audioContext.addEventListener('statechange',audioStateChanged);
  }
  if(!audioPlaying())audioContext.resume().then(audioStateChanged).catch(e=>{
   if(fromGesture)report('error','无法开始伴音：'+e.message);
   audioStateChanged();
  });
  audioStateChanged();
 }catch(e){
  report('error','无法建立伴音播放器：'+e.message);
  audioOffered=false;audioStateChanged();
 }
}
enableAudio.onclick=()=>ensureAudioPlayback(true);
function packetTimestamp(u){
 const time=new DataView(u.buffer,u.byteOffset+1,8);
 return time.getUint32(0)*4294967296+time.getUint32(4);
}
function onAudioPacket(u){
 if(!audioPlaying()||u.length<17||document.hidden)return;
 audioPackets.push({u,stamp:packetTimestamp(u),arrival:performance.now()/1000});
 if(audioPackets.length>180){audioPackets.shift();audioDropped++}
}
function videoClock(){
 if(useWebCodecs)return videoStamp!==null&&performance.now()-videoStampAt<400?videoStamp:null;
 if(video.paused||!shown||video.readyState<2)return null;
 const index=Math.round(video.currentTime/frameSeconds);
 for(let offset=0;offset<4;offset++){
  const stamp=mseAudioClock.get(index-offset);
  if(stamp!==undefined)return stamp+offset*frameSeconds*1e6;
 }
 return null;
}
// Use video as a starting alignment hint. CarPlay often sends no new picture while its
// dashboard is static, so continuous audio must run on its own RTP/sample clock.
const audioBaseBuffer=0.18,audioMaxTarget=0.42,audioScheduleLimit=0.55,audioBacklogLimit=0.95;
function newAudioStream(rate,channels){
 return {rate,channels,target:audioBaseBuffer,lastAdjustment:0,underruns:0,gaps:0,last:null};
}
function adjustAudioBuffer(state,packet,previous,underrun){
 if(!previous)return;
 const sourceDelta=(packet.stamp-previous.stamp)/1e6;
 const jitter=packet.arrival-previous.arrival-sourceDelta;
 if(sourceDelta>0&&sourceDelta<0.65&&(underrun||jitter>0.06)){
  const extra=underrun?0.05:0.02;
  state.target=Math.min(audioMaxTarget,Math.max(state.target+extra,audioBaseBuffer+Math.min(0.24,Math.max(0,jitter))));
  state.lastAdjustment=packet.arrival;
 }else if(Math.abs(jitter)<0.025&&packet.arrival-state.lastAdjustment>8){
  state.target=Math.max(audioBaseBuffer,state.target-0.015);state.lastAdjustment=packet.arrival;
 }
}
function drainAudio(){
 if(!audioPlaying()||document.hidden)return;
 const clock=videoClock(),current=audioContext.currentTime;
 const pending=audioPackets;audioPackets=[];
 const deferred=new Set(),newest=new Map();
 for(const packet of pending)newest.set(packet.u[14],packet.stamp);
 for(const packet of pending){
  const u=packet.u,wire=new DataView(u.buffer,u.byteOffset,u.byteLength);
  const rate=wire.getUint32(9),channels=u[13],stream=u[14],frames=(u.length-15)/(2*channels);
  if(rate<8000||rate>48000||channels<1||channels>2||!Number.isInteger(frames)||frames<1||frames>4096){audioDropped++;continue}
  if(newest.get(stream)-packet.stamp>audioBacklogLimit*1e6){audioDropped++;continue}
  if(deferred.has(stream)){audioPackets.push(packet);continue}
  const duration=frames/rate;
  let state=audioSchedule.get(stream);
  if(!state){state=newAudioStream(rate,channels);audioSchedule.set(stream,state)}
  const previous=state.last,formatChanged=state.rate!==rate||state.channels!==channels;
  const elapsed=previous?(packet.stamp-previous.stamp)/1e6:0;
  if(previous&&!formatChanged&&elapsed<=0&&elapsed> -0.25){audioDropped++;continue}
  let gap=previous?elapsed-previous.duration:0;
  if(Math.abs(gap)<0.012)gap=0;
  const follows=!!previous&&!formatChanged&&elapsed>0&&gap<0.25;
  // Do not turn a burst of missing packets into a growing queue of silence.
  const continuous=follows?previous.end+Math.min(0.025,Math.max(0,gap)):0;
  const queued=!!previous&&previous.end>current;
  const underrun=follows&&continuous<current+0.004;
  // Defer excess future packets rather than dropping a valid burst just because a
  // frame is too far ahead to submit to Web Audio right now.
  if(continuous>current+audioScheduleLimit||(queued&&previous.end>current+audioScheduleLimit)){
   deferred.add(stream);audioPackets.push(packet);continue;
  }

  adjustAudioBuffer(state,packet,formatChanged?null:previous,underrun);
  if(underrun)state.underruns++;
  if(previous&&!formatChanged&&gap>0)state.gaps++;
  const lead=clock===null?0:(packet.stamp-clock)/1e6;
  const delay=Math.min(audioMaxTarget,Math.max(state.target,lead+0.08));
  const at=follows&&!underrun?continuous:Math.max(current+delay,previous?previous.end:0);
  // Keep the sender and output sample clocks aligned over long playback.
  const speed=Math.max(0.995,Math.min(1.005,1+(at-current-state.target)*0.04));
  const fadeFrames=!follows||underrun||gap>0?Math.min(frames,Math.ceil(rate*0.006)):0;
  const audio=audioContext.createBuffer(channels,frames,rate);
  for(let ch=0;ch<channels;ch++){
   const plane=audio.getChannelData(ch);
   for(let i=0;i<frames;i++){
    const gain=i<fadeFrames?i/fadeFrames:1;
    plane[i]=wire.getInt16(15+2*(i*channels+ch),true)/32768*gain;
   }
  }
  const source=audioContext.createBufferSource();
  source.buffer=audio;source.playbackRate.value=speed;
  source.connect(audioContext.destination);activeAudio.add(source);
  source.onended=()=>{activeAudio.delete(source);source.disconnect()};
  source.start(at);
  state.rate=rate;state.channels=channels;
  state.last={stamp:packet.stamp,arrival:packet.arrival,end:at+duration/speed,duration};
 }
}
function audioStats(){
 if(!audioPlaying())return [];
 const stats=[];
 for(const [id,state] of audioSchedule){
  if(!state.last)continue;
  const queued=Math.max(0,(state.last.end-audioContext.currentTime)*1000).toFixed(0);
  stats.push(`音频 ${id} PCM16 · ${state.rate/1000} kHz / ${state.channels} 声道 · 输出 ${audioContext.sampleRate/1000} kHz`,
   `缓冲 ${queued} / 目标 ${Math.round(state.target*1000)} ms · 欠载 ${state.underruns} · 缺口 ${state.gaps}`);
 }
 if(audioDropped)stats.push(`音频丢弃 ${audioDropped} 包`);
 return stats;
}
setInterval(drainAudio,20);

// ---------- connection ----------
function teardown(){
 clearTimeout(firstFrameTimer);
 if(ws){ws.onopen=ws.onmessage=ws.onclose=ws.onerror=null;try{ws.close()}catch(e){}ws=null}
 fmt=null;shown=false;receiverReady=false;clockOffset=null;bestRtt=Infinity;
 if(lastReadout?.speedMotion?.instant===true)speedDisplay.updateInstant('—',0);
 lastReadout=null;speedDisplay.reset();
 audioOffered=false;clearAudio();audioStateChanged();
 teardownMSE();teardownWC();
}
function restart(reason,notify=true){
 showLeanCalibration(null);
 if(retryTimer)return;
 if(notify)report('error',reason);
 holdFrame();teardown();
 // Exponential backoff with ±20% jitter so several viewers do not reconnect in lockstep.
 const delay=Math.min(10000,500*2**attempt)*(0.8+Math.random()*0.4);attempt=Math.min(attempt+1,6);
 setStatus(`${reason}，${(delay/1000).toFixed(1)} 秒后重连…`,'bad');
 retryTimer=setTimeout(()=>{retryTimer=0;boot()},delay);
}
function boot(){
 video.hidden=useWebCodecs;view.hidden=!useWebCodecs;
 window.rideDeckPlayerBooted=true;
 if(typeof WebSocket!=='function'){setStatus('此浏览器缺少 WebSocket。请更新车机浏览器或 Android System WebView。','bad');return}
 if(!useWebCodecs&&!canMSE){setStatus('此浏览器缺少兼容播放器（MediaSource）。请更新浏览器，或在支持 WebCodecs 的浏览器中使用 HTTPS。','bad');return}
 connect();
}
// Keep the same identity across socket reconnects, with a separate identity for each page.
const viewerBytes=new Uint8Array(16);
if(window.crypto&&typeof window.crypto.getRandomValues==='function'){window.crypto.getRandomValues(viewerBytes)}
else{for(let i=0;i<16;i++)viewerBytes[i]=Math.floor(Math.random()*256)}
viewerBytes[6]=(viewerBytes[6]&15)|64;viewerBytes[8]=(viewerBytes[8]&63)|128;
const viewerHex=Array.from(viewerBytes,b=>b.toString(16).padStart(2,'0')).join('');
const viewerID=viewerHex.replace(/^(........)(....)(....)(....)(............)$/,'$1-$2-$3-$4-$5');
function connect(){
 setStatus('正在连接 RideDeck…');
 ws=new WebSocket(`${location.protocol==='https:'?'wss':'ws'}://${location.host}/stream`);ws.binaryType='arraybuffer';
 ws.onopen=()=>{
  ping();
  const ready=()=>{
   receiverReady=true;setStatus('已连接，等待 CarPlay…');
   // Only RideDeck knows when the iPhone can respond to keyframe requests.
   send({type:'ready',decoder:useWebCodecs?'webcodecs':'mse',viewer:viewerID,audioClock:!!AudioContextClass,readoutVisible:!document.hidden});sendDisplay();requestAudio()
  };
  if(useWebCodecs){ready();return}
  setStatus('已连接，正在启动播放器…');bootMSE(ready)
 };
 ws.onmessage=e=>{if(typeof e.data==='string')onText(JSON.parse(e.data));else{const u=new Uint8Array(e.data);if(u[0]===3){onAudioPacket(u);return}received++;useWebCodecs?onPacketWC(u):onBinaryMSE(u)}};
 ws.onclose=()=>restart('连接已断开',false);ws.onerror=()=>{};
}
// Align telemetry to the full CarPlay canvas. In navigation mode only the existing player
// moves into the center viewport; its decoded size, frame rate and aspect-fit stay unchanged.
let readoutWindow=null,picturePlacement='',restoreSidebar=false,lastReadout=null,lastPanelSig='',lastDashboardSig='';
let lastReadoutAt=0,sportSpeedWriter=null;
/*speed-display-script*/
function withoutSpeed(m){const {speed,ratio,speedMotion,...rest}=m;return rest}
function alignReadout(el){
 const vw=fmt&&fmt.width||window.innerWidth,vh=fmt&&fmt.height||window.innerHeight;
 const s=Math.min(window.innerWidth/vw,window.innerHeight/vh),w=vw*s,h=vh*s;
 const x=(window.innerWidth-w)/2,y=(window.innerHeight-h)/2;
 Object.assign(el.style,{left:x+'px',top:y+'px',width:w+'px',height:h+'px'});
 return {x,y,w,h};
}
function fitReadoutPicture(map,bounds,spec){
 const vw=fmt&&fmt.width||bounds.w,vh=fmt&&fmt.height||bounds.h;
 const percent=Math.max(0,Math.min(14,Number(spec.sidebarPercent)||0));
 const dock=vw>=vh*spec.minAspect?Math.round(vw*percent/100):0;
 const trim=restoreSidebar?0:dock,left=spec.sidebarOnRight?0:trim;
 const availableW=bounds.w*map[2],availableH=bounds.h*map[3];
 const scale=Math.min(availableW/(vw-trim),availableH/vh);
 const w=(vw-trim)*scale,h=vh*scale;
 const x0=bounds.x+bounds.w*map[0]+(availableW-w)/2,y0=bounds.y+bounds.h*map[1]+(availableH-h)/2;
 return {clip:{x0,y0,w,h},full:{x0:x0-left*scale,y0,w:vw*scale,h},dock};
}
function placeReadoutPicture(frame){
 const values=frame?[frame.clip.x0,frame.clip.y0,frame.clip.w,frame.clip.h,frame.full.x0,frame.full.w]:null;
 const key=values?values.join(','):'';
 // The button also follows the selected dock policy when two placements happen to be equal.
 const button=$('#mapSidebar');
 button.hidden=!frame||!frame.dock;
 if(!button.hidden){
  const text=restoreSidebar?button.dataset.hide:button.dataset.show;
  if(button.textContent!==text)button.textContent=text;
 }
 if(picturePlacement===key)return;
 clearFingers();picturePlacement=key;readoutWindow=frame;
 const layer=$('#picture');
 if(frame){
  const {clip,full}=frame;
  Object.assign(layer.style,{left:clip.x0+'px',top:clip.y0+'px',width:clip.w+'px',height:clip.h+'px'});
  layer.style.setProperty('--frame-left',(full.x0-clip.x0)+'px');
  layer.style.setProperty('--frame-width',full.w+'px');
 }else layer.removeAttribute('style');
 document.body.classList.toggle('navigation-on',!!frame);
}
function readoutSpeedField(m){
 return m.type==='dashboard'?m:m.panels?.find(p=>p.kind==='speed'&&p.visible&&p.showSpeed);
}
function suspendReadoutSpeed(){
 if(lastReadout?.speedMotion?.instant!==true)return;
 // Don't show cached high-sensitivity speed after a hidden tab resumes. Wait for a fresh full readout.
 const field=readoutSpeedField(lastReadout);
 if(field){field.speed='—';field.ratio=0}
 lastReadout.speedEpoch=null;
}
function receiveReadout(message){
 lastReadout=message;lastReadoutAt=performance.now();
 if(document.hidden)suspendReadoutSpeed();
 else refreshReadout();
}
function receiveReadoutSpeed(message){
 if(document.hidden||lastReadout?.speedMotion?.instant!==true||typeof message.speedEpoch!=='string'||
    message.speedEpoch!==lastReadout.speedEpoch||typeof message.speed!=='string'||!Number.isFinite(message.ratio))return;
 const field=readoutSpeedField(lastReadout);
 if(!field)return;
 field.speed=message.speed;field.ratio=Math.max(0,Math.min(1,message.ratio));
 speedDisplay.updateInstant(field.speed,field.ratio);
}
function refreshReadout(){
 if(document.hidden)return;
 if(lastReadout&&lastReadout.type==='dashboard')applyDashboard(lastReadout);
 else applyReadout(lastReadout);
}
function applyGravity(p,bounds){
 const tile=$('#gravityDial');
 const side=p?Math.min(p.w*bounds.w,p.h*bounds.h):0;
 if(!(side>0)){tile.hidden=true;return false}
 const put=(style,name,value)=>{if(style[name]!==value)style[name]=value};
 put(tile.style,'left',p.x*100+'%');put(tile.style,'top',p.y*100+'%');
 put(tile.style,'width',side+'px');put(tile.style,'height',side+'px');
 tile.classList.toggle('g-warning',p.gLimit===true);
 const alpha=Number.isFinite(p.gFill)?Math.min(1,Math.max(0,p.gFill)):1;
 put($('#gravityFill').style,'opacity',String(alpha));
 for(const key of ['gTop','gBottom','gLeft','gRight']){
  const label=$('#'+key),text=typeof p[key]==='string'?p[key]:'';
  if(label.textContent!==text)label.textContent=text;
  const available=key==='gLeft'||key==='gRight'?51:95;
  put(label.style,'fontSize',text.length*12>available?(available*20/(text.length*12))+'px':'');
 }
 const dot=$('#gravityMarker'),hasPoint=Number.isFinite(p.gX)&&Number.isFinite(p.gY);
 const stationary=tile.hidden||dot.style.visibility==='hidden';
 put(dot.style,'visibility',hasPoint?'visible':'hidden');
 put(dot.style,'transition',stationary||!hasPoint?'none':'');
 if(hasPoint){
  const scale=55.5/Math.max(1,Math.hypot(p.gX,p.gY));
  put(dot.style,'transform','translate('+p.gX*scale+'px,'+p.gY*scale+'px)');
 }
 tile.hidden=false;return true;
}
function applyReadout(m){
 const el=$('#telemetry'),bounds=alignReadout(el),base=$('#telemetryBody');
 restoreSidebar=false;placeReadoutPicture(null);
 const panels=largeReadout&&m&&Array.isArray(m.panels)?m.panels.filter(p=>p.visible):[];
 const hasGravity=applyGravity(panels.find(p=>p.kind==='gravity'),bounds);
 const bodyPanels=panels.filter(p=>p.kind!=='gravity');
 if(!bodyPanels.length&&!hasGravity){
  if(!el.hidden)base.innerHTML='';
  speedDisplay.reset();sportSpeedWriter=null;
  el.hidden=true;lastPanelSig='';lastDashboardSig='';return
 }
 const H=bounds.h,speed=bodyPanels.find(p=>p.kind==='speed'&&p.showSpeed);
 const animated=speedDisplay.track(speed&&m.speedMotion,'panels',speed?.speed,speed?.ratio,lastReadoutAt);
 const sig=JSON.stringify(animated?bodyPanels.map(p=>p===speed?withoutSpeed(p):p):bodyPanels)+'|'+Math.round(H);
 if(sig===lastPanelSig){speedDisplay.bind(base);el.hidden=false;return}
 lastPanelSig=sig;lastDashboardSig='';sportSpeedWriter=null;
 base.innerHTML=bodyPanels.map(function(p){
  const cls=p.accent==='warn'?' warn':p.accent==='danger'?' danger':'';
  const u=Math.max(8,p.h*H);
  const pos='left:'+(p.x*100).toFixed(2)+'%;top:'+(p.y*100).toFixed(2)+'%;width:'+(p.w*100).toFixed(2)+'%;height:'+(p.h*100).toFixed(2)+'%;--u:'+u.toFixed(1)+'px';
  const esc=s=>String(s).replace(/[&<>"]/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c]));
  let body='';
  if(p.kind==='speed'){
   if(p.showSpeed)body+='<div class="row"><b class="speedval" data-speed-value>'+esc(p.speed)+'</b><span class="unit">'+esc(p.unit)+'</span></div><div class="bar"><i data-speed-bar class="'+(p.danger?'danger':'')+'" style="width:'+(p.ratio*100).toFixed(1)+'%"></i></div>';
   const l=p.showPeak?'<span>'+esc(p.peakLabel)+' <b>'+esc(p.peak)+'</b> '+esc(p.unit)+'</span>':'';
   const r=p.showGear?'<span>'+esc(p.gearLabel)+' <b>'+esc(p.gear)+'</b></span>':'';
   if(l||r)body+='<div class="smeta">'+l+r+'</div>';
  }else if(p.kind==='lean'){
   const val=p.showAngle?'<b class="leanval">'+esc(p.value)+'</b>':'';
   if(p.showAngle){
    const l=p.showDirection?'<span class="lean-dir'+(p.left?' on':'')+'">'+esc(p.leftWord)+'</span>':'<span></span>';
    const r=p.showDirection?'<span class="lean-dir right'+(p.right?' on':'')+'">'+esc(p.rightWord)+'</span>':'<span></span>';
    body+='<div class="leanrow">'+l+val+r+'</div>';
   }else if(p.showDirection){
    body+='<div class="leanrow"><span class="cvalue">'+esc(p.direction)+'</span></div>';
   }
   if(p.showScale){
    const ticks=(p.ticks||[]).map(t=>'<span>'+esc(t)+'</span>').join('');
    body+='<div class="lean-scale"><span class="lean-mid"></span><span class="lean-ball" style="left:'+(p.position*100).toFixed(1)+'%"></span></div>';
    body+='<div class="lean-ticks">'+ticks+'</div>';
   }
  }else if(p.kind==='battery'){
   if(p.showSoc)body+='<div class="row"><span class="batt"><i style="width:'+Math.max(0,p.socRatio*100-4).toFixed(1)+'%"></i></span><b class="socval">'+esc(p.soc)+'<span class="unit">%</span></b></div>';
   const l=p.showVoltage?'<span>'+esc(p.voltageLabel)+' <b>'+esc(p.voltage)+'</b> V</span>':'';
   const r=p.showCurrent?'<span>'+esc(p.currentLabel)+' <b>'+esc(p.current)+'</b> A</span>':'';
   if(l||r)body+='<div class="bmeta">'+l+r+'</div>';
  }
  return '<div class="tpanel'+cls+'" style="'+pos+'"><div class="tt">'+esc(p.title)+'</div>'+body+'</div>';
 }).join('');
 speedDisplay.bind(base,null,true);
 el.hidden=false;
}
function dashboardWindowStyle(frame,bounds,spec){
 const {clip}=frame;
 const pct=n=>`${Number((n*100).toFixed(2))}%`;
 const unitInterval=(n,fallback)=>Math.min(.49,Math.max(0,Number.isFinite(n)?n:fallback));
 const width=unitInterval(spec.sideFeather,.145),height=unitInterval(spec.verticalFeather,.09);
 const cover=unitInterval(spec.sideCover,.036);
 return `left:${clip.x0-bounds.x}px;top:${clip.y0-bounds.y}px;width:${clip.w}px;height:${clip.h}px;--sx:${pct(width)};--sy:${pct(height)};--side-cover:${pct(Math.min(width,cover))}`;
}
const SPORT_ART=/*sport-artwork*/null;
// Use the same fitted video rect for the backdrop and touch, without stretching or cropping vertically.
function sportMapBackdrop({clip},bounds,spec,wide){
 const x=clip.x0-bounds.x,y=clip.y0-bounds.y,side=clip.w*spec.sideFeather;
 const reach=bounds.w*spec.wideClearInset,limit=clip.w*spec.wideSideLimit;
 const fade=gap=>wide?Math.min(limit,Math.max(side,reach-gap)):side;
 const style=`left:${x}px;top:${y}px;width:${clip.w}px;height:${clip.h}px;--fade-left:${fade(x)}px;--fade-right:${fade(bounds.w-x-clip.w)}px;--fade-y:${clip.h*spec.verticalFeather}px`;
 return `<div class="smap${wide?' wide':''}" style="${style}"></div>`;
}
function sportDashboard(m,bounds,frame,validRect,esc){
 const g=m.sport,art=SPORT_ART;
 if(!g||!art||!(bounds.w>0&&bounds.h>0))return '';
 const compact=bounds.w<bounds.h*(Number(g.minAspect)||1.25);
 const stage=compact?(frame?g.compactMapStage:g.compactStage):g.wideStage,foot=compact?(frame?g.compactMapFooter:g.compactFooter):g.footer;
 if(!validRect(stage)||!validRect(foot))return '';
 const scene=stage.slice(),cards=foot.slice();
 if(compact){
  const aspect=bounds.w/bounds.h;
  scene[3]=Math.min(stage[3],aspect*g.compactArtHeightPerWidth);
  scene[1]+=(stage[3]-scene[3])*g.compactStageTopBias;
  cards[3]=Math.min(foot[3],aspect*g.compactFooterHeightPerWidth);
  if(!frame)cards[1]=scene[1]+scene[3]+g.compactFooterGap;
 }
 const [X,Y,W,H]=art.viewBox,pct=([x,y,w,h])=>`left:${x*100}%;top:${y*100}%;width:${w*100}%;height:${h*100}%`;
 const f=n=>Number(n.toFixed(3)),xy=p=>p.map(f).join(' ');
 const path=(p,close=false)=>`M${p.map(xy).join(' L')}${close?'Z':''}`;
 const paint=(p,fill,opacity=1,cls='')=>`<path${cls?' class="'+cls+'"':''} d="${path(p,true)}" fill="${fill}" opacity="${opacity}"/>`;
 const line=(p,w,color,opacity=1,cls='')=>`<path${cls?' class="'+cls+'"':''} d="${path(p)}" fill="none" stroke="${color}" stroke-width="${w}" opacity="${opacity}" stroke-linejoin="round" stroke-linecap="round"/>`;
 const ink=id=>`url(#cockpit-${id})`;
 const gradient=(id,x1,y1,x2,y2,stops)=>`<linearGradient id="cockpit-${id}" gradientUnits="userSpaceOnUse" x1="${x1}" y1="${y1}" x2="${x2}" y2="${y2}">${stops.map(([offset,color,alpha=1])=>`<stop offset="${offset}" stop-color="${color}" stop-opacity="${alpha}"/>`).join('')}</linearGradient>`;
 const axes=art.wings.map(wing=>[0,wing.outer[2][1],0,wing.outer[0][1]]);
 const defs=gradient('glass',0,42,0,400,[[0,'#0c1729'],[.48,'#070e1a'],[1,'#091321']])
  +gradient('facet',480,77,537,370,[[0,'#184582'],[.42,'#133b73'],[.77,'#125da6'],[1,'#15447d']])
  +gradient('blueStrip',0,80,0,355,[[0,'#3e9fff',.8],[.43,'#1b80e7',.62],[.89,'#1b80e7',0]])
  +gradient('redStrip',0,80,0,355,[[0,'#e42d71',.71],[.44,'#ec254c',.76],[.85,'#ec254c',0]])
  +gradient('groove0',...axes[0],[[0,'#143056'],[.45,'#122746'],[1,'#114f83']])
  +gradient('groove1',...axes[1],[[0,'#4a101e'],[.45,'#2e1021'],[1,'#6e1422']])
  +gradient('fill0',...axes[0],[[0,'#1b53a1'],[.56,'#1085e8'],[1,'#57d9ff']])
  +gradient('fill1',...axes[1],[[0,'#a50921'],[.53,'#f42b38'],[1,'#ff3040']]);
 const mapBehindWings=!!frame&&!compact;
 const backdrop=frame?sportMapBackdrop(frame,bounds,g.mapBackdrop,mapBehindWings):'';
 let face='';
 if(!frame){
  face=paint(art.shell,ink('glass'),1,'s-shell');
  art.facets.forEach((p,i)=>{face+=paint(p,ink('facet'),1,i===3?'scenter':'s-facet')});
  art.slivers.forEach(p=>{face+=paint(p,'#091632',.20)});
  art.stripes.forEach((p,i)=>{face+=paint(p,ink(i?'redStrip':'blueStrip'),1,'s-stripe')});
  art.etching.forEach(p=>{face+=line(p,1.35,'#69acdf',.25)});
 }
 const digits=(value,[x,y,w,h],color,right=false)=>{
  const s=String(value);
  if(!/^[0-9]+$/.test(s))return '';
  const dx=Math.min(h*1.27,w/(s.length+(s.length-1)*.13)),dy=Math.min(h,dx/1.12),gap=dx*.13;
  const span=(dx+gap)*s.length-gap,first=x+(right?w-span:(w-span)/2);
  return [...s].map((d,i)=>{
   const n=Number(d),a=n===0?art.zero:n===1?[art.one]:art.segments.filter((_,j)=>art.digitMasks[n]&(1<<j));
   return `<path class="s-digit" d="${a.map(p=>path(p,true)).join(' ')}" fill="${color}" fill-rule="${n===0?'evenodd':'nonzero'}" transform="translate(${f(first+i*(dx+gap))} ${f(y+(h-dy)/2)}) scale(${f(dx)} ${f(dy)})"/>`;
  }).join('');
 };
 const lettering=(value,[x,y,w,h],size,color,anchor='middle',weight=850)=>{
  const s=String(value),em=[...s].reduce((sum,c)=>sum+(c.codePointAt(0)<0x250?.64:1),0);
  return `<text x="${f(anchor==='middle'?x+w/2:anchor==='end'?x+w:x)}" y="${f(y+h/2)}" dominant-baseline="central" text-anchor="${anchor}" fill="${color}" font-size="${f(Math.min(size,w/Math.max(1,em)))}" font-weight="${weight}">${esc(s)}</text>`;
 };
 const at=(t,[base,elbow,top])=>{
  const y=base[1]+(top[1]-base[1])*t,[a,b]=y>=elbow[1]?[base,elbow]:[elbow,top];
  return [a[0]+(b[0]-a[0])*(y-a[1])/(b[1]-a[1]),y];
 };
 const edge=(t,points)=>{const tip=at(t,points);return tip[1]<points[1][1]?[points[0],points[1],tip]:[points[0],tip]};
 const band=(w,i,level)=>level>0?paint([...edge(level,w.outer),...edge(level,w.inner).reverse()],ink('fill'+i),1,'sprogress'):'';
 const tip=(w,level)=>{
  const cursor=[at(level,w.outer),at(level,w.inner)];
  return line(cursor,7,'#060a11')+line(cursor,3.8,'#fff',1,'stip');
 };
 const wingValue=(w,left,value,danger)=>{
  const read=w.readout,[rx,ry,rw,rh]=read,color=danger?'#ff273a':'#fff';
  return (left&&digits(value,[rx,ry+3,rw,rh-6],color))||lettering(value,read,left?44:39,color);
 };
 const speedGroup=(name,body)=>`<g data-sport-${name}>${body}</g>`;
 sportSpeedWriter=root=>{
  const fill=root.querySelector('[data-sport-fill]'),marker=root.querySelector('[data-sport-tip]'),number=root.querySelector('[data-sport-number]');
  if(!fill||!marker||!number)return null;
  const w=art.wings[0];let previousLevel=null,previousText=null;
  return (text,level)=>{
   if(level!==previousLevel){fill.innerHTML=band(w,0,level);marker.innerHTML=tip(w,level);previousLevel=level}
   if(text!==previousText){number.innerHTML=wingValue(w,true,text,m.danger);previousText=text}
  };
 };
 const wing=(w,i,metric,ticks,ratio,danger=false)=>{
  const left=i===0,color=left?'#2e9dff':'#ff273a',light=left?'#79dfff':'#ff6370',dim='#b6d1eb';
  const level=Number.isFinite(ratio)?Math.max(0,Math.min(1,ratio)):0;
  const outer=[...w.outer].reverse(),inner=[...w.inner].reverse();
  const endX=mapBehindWings?X+W*(left?g.mapFloorEnd:1-g.mapFloorEnd):w.floor[0];
  const floor=[endX,w.floor[1]],spill=mapBehindWings?w.spill.map(([x,y])=>[left?Math.min(x,endX):Math.max(x,endX),y]):w.spill;
  let out=paint(spill,color,.20)+paint([...w.outer,...inner],ink('groove'+i),1,'s-groove');
  const fill=band(w,i,level);
  out+=left?speedGroup('fill',fill):fill;
  const main=[w.roof,...outer,floor];
  out+=line(main,15,color,.07)+line(main,9,color,.23)+line(main,5,color,1,'s-outer-rail')+line(main,2,light,.76)+line([w.roof,...inner,floor],2.6,light,.79,'s-inner-rail');
  const scale=Array.isArray(ticks)?ticks.slice(0,9):[];
  for(let j=0;j<scale.length;j++){
   const [x,y]=at(j/Math.max(1,scale.length-1),w.outer),sign=left?-1:1,anchor=x+sign*15;
   const tw=Math.min(76,left?anchor-X-3:X+W-anchor-3),r=[left?anchor-tw:anchor,y-9,tw,18];
   out+=line([[x+sign*2,y],[x+sign*9,y]],1.6,light,.64);
   if(scale[j]&&(!compact||j%2===0))out+=(left&&digits(scale[j],r,dim,true))||lettering(scale[j],r,20,left?dim:light,left?'end':'start');
  }
  if(!metric)return '<g class="swing '+(left?'left':'right')+'">'+out+'</g>';
  const cursor=Number.isFinite(ratio)?tip(w,level):'';
  out+=left?speedGroup('tip',cursor):cursor;
  const [rx,ry,rw,rh]=w.readout,value=wingValue(w,left,metric.value,danger);
  out+=lettering(metric.label,w.legend,16,light,left?'start':'end',500);
  out+=left?speedGroup('number',value):value;
  if(left)out+=lettering(metric.label,[rx,ry+rh+1,rw,20],16,dim,'middle',500);
  return '<g class="swing '+(left?'left':'right')+'">'+out+'</g>';
 };
 const width=bounds.w*cards[2],gap=width*g.footerTileGap,count=art.footerShapes.length,column=(width-(count-1)*gap)/count;
 // Fit to the text box without measuring the DOM after every telemetry update.
 const textFit=(value,limit)=>{
  let ems=0;
  for(const c of String(value))ems+=c===' '||c==='.'||c===':'?.34:'mMwW'.includes(c)?.94:c.codePointAt(0)<0x250?.64:1.04;
  return f(Math.min(limit,.70/Math.max(1,ems)));
 };
 const stats=`<div class="sfooter" style="${pct(cards)};--foot:${bounds.h*cards[3]}px;--column:${column}px;--tile-gap:${gap}px">${art.footerShapes.map((shape,i)=>{
  const p=(m.stats||[])[i],clip=shape.map(([x,y])=>`${f(x*100)}% ${f(y*100)}%`).join(',');
  const fit=p?`;--label-fit:${textFit(p.label,.148)};--value-fit:${textFit(p.value,.229)}`:'';
  return `<div style="clip-path:polygon(${clip})${fit}">${p?`<span>${esc(p.label)}</span><b>${esc(p.value)}</b>`:''}</div>`;
 }).join('')}</div>`;
 return `<div class="dash sport${frame?' with-map':''}${compact?' compact':''}">${backdrop}<svg class="sface" style="${pct(scene)}" viewBox="${art.viewBox.join(' ')}" preserveAspectRatio="none" aria-hidden="true"><defs>${defs}</defs><g>${face}</g>${wing(art.wings[0],0,{label:m.unit,value:m.speed},m.ticks,m.ratio,m.danger)}${wing(art.wings[1],1,m.secondary,m.secondaryTicks,m.secondaryLevel)}</svg>${stats}</div>`;
}
function applyDashboard(m){
 const el=$('#telemetry'),bounds=alignReadout(el),base=$('#telemetryBody');
 const skin=['neon','race','minimal','track','navigation','sport'].includes(m.skin)?m.skin:'neon';
 if(!largeReadout){applyReadout(null);return}
 applyGravity(null);
 const mapSpec=(skin==='navigation'||skin==='sport')&&m.map;
 const compact=!!mapSpec&&bounds.w<bounds.h*mapSpec.minAspect;
 const map=mapSpec&&(compact?mapSpec.compact:mapSpec.wide);
 const wingFrame=mapSpec&&(compact?mapSpec.compactWing:mapSpec.wideWing);
 const validRect=r=>Array.isArray(r)&&r.length===4&&r.every(n=>Number.isFinite(n)&&n>=0&&n<=1)
   &&r[2]>0&&r[3]>0&&r[0]+r[2]<=1&&r[1]+r[3]<=1;
 const mapIsValid=validRect(map)&&(skin==='sport'||validRect(wingFrame));
 if(!mapIsValid)restoreSidebar=false;
 const frame=mapIsValid?fitReadoutPicture(map,bounds,mapSpec):null;
 if(skin==='sport'&&!frame&&!readoutWindow)clearFingers();
 placeReadoutPicture(frame);
 const H=compact?Math.min(bounds.h,bounds.w*.85):bounds.h;
 const sportSize=skin==='sport'?'|'+bounds.w+'x'+bounds.h:'';
 const animated=speedDisplay.track(m.speedMotion,'dashboard/'+skin,m.speed,m.ratio,lastReadoutAt);
 const sig=JSON.stringify(animated?withoutSpeed(m):m)+'|'+Math.round(H)+'|'+compact+'|'+picturePlacement+sportSize;
 if(sig===lastDashboardSig){speedDisplay.bind(base,sportSpeedWriter);el.hidden=false;return}
 lastDashboardSig=sig;lastPanelSig='';sportSpeedWriter=null;
 const esc=s=>String(s).replace(/[&<>"]/g,c=>({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c]));
 const stats='<div class="dstats">'+(m.stats||[]).map(p=>p?'<div><span>'+esc(p.label)+'</span><b>'+esc(p.value)+'</b></div>':'<div></div>').join('')+'</div>';
 const speed='<div class="dspeed"><span data-speed-value>'+esc(m.speed)+'</span><span class="dunit">'+esc(m.unit)+'</span></div>';
 const style='--u:'+H.toFixed(1)+'px';
 const ratio=n=>Math.max(0,Math.min(1,Number(n)||0));
 let body;
 if(skin==='sport'){
  body=sportDashboard(m,bounds,frame,validRect,esc);
 }else if(frame){
  const windowStyle=dashboardWindowStyle(frame,bounds,mapSpec);
  const pct=n=>`${Number((n*100).toFixed(2))}%`;
  const [wx,wy,ww,wh]=wingFrame;
  const reach=Math.min(.5-wx-ww, Math.max(0,Number(mapSpec.railReach)||.215));
  const wingStyle=`;--wing-side:${pct(wx)};--wing-top:${pct(wy)};--wing-width:${pct(ww)};--wing-height:${pct(wh)};--rail-start:${pct(wx+ww)};--rail-reach:${pct(Math.max(0,reach))}`;
  const tone=m.danger?' danger':'';
  const rails=compact?'':'<i class="drail top'+tone+'"></i><i class="drail bottom'+tone+'"></i><i class="drail right top"></i><i class="drail right bottom"></i>';
  const wing=(side,value,level,ticks,danger)=>{
   const edge='M100 100H47L5 50L49 0H100';
   let marks='';
   if(!compact){
    for(let i=0;i<=8;i++){
     const y=i*12.5,x=5+(y<50?44:42)*Math.abs(y-50)/50;
     marks+='<path d="M'+x+' '+y+'h8" stroke="currentColor" stroke-width=".6" opacity=".62"/>';
    }
   }
   const shade='wingShade-'+side;
   const gauge='<svg viewBox="0 0 100 100" preserveAspectRatio="none" aria-hidden="true">'
    +'<defs><linearGradient id="'+shade+'"><stop stop-color="currentColor" stop-opacity=".12"/><stop offset=".45" stop-color="currentColor" stop-opacity=".06"/><stop offset="1" stop-color="currentColor" stop-opacity="0"/></linearGradient></defs>'
    +'<path d="'+edge+'Z" fill="url(#'+shade+')"/>'
    +'<path d="'+edge+'" fill="none" stroke="currentColor" stroke-width="2.1" opacity=".25" stroke-linejoin="round"/>'
    +'<path d="'+edge+'" fill="none" stroke="currentColor" stroke-width=".85" opacity=".86" stroke-linejoin="round"/>'
    +(side==='left'||ratio(level)>0?'<path '+(side==='left'?'data-speed-rail ':'')+'d="'+edge+'" fill="none" pathLength="1" stroke="currentColor" stroke-width="1.6" stroke-dasharray="'+ratio(level)+' 1" stroke-linejoin="round"/>':'')
    +marks+'</svg>';
   const numbers=compact?'':(ticks||[]).slice(0,5).map((t,i)=>{
    const y=100-i*25,x=5+(y<50?44:42)*Math.abs(y-50)/50;
    return '<span class="dtick" style="left:'+x+'%;top:'+y+'%">'+esc(t)+'</span>';
   }).join('');
   const digits=value?String(value.value):'';
   const em=[...digits].reduce((sum,ch)=>sum+(ch.codePointAt(0)<0x250?.64:1),0);
   const fontSize=Math.min(H*(side==='left'?.16:.106),bounds.w*ww*.68/Math.max(1,em));
   const speedFit=side==='left'?' data-speed-value data-speed-fit="'+(H*.16)+','+(bounds.w*ww*.68)+'"':'';
   const label=value?'<div class="dvalue"'+speedFit+' style="font-size:'+fontSize.toFixed(2)+'px">'+esc(digits)+'</div><div class="dlabel">'+esc(value.label)+'</div>':'';
   return '<div class="dwing '+side+(danger?' danger':'')+'">'+gauge+numbers+label+'</div>';
  };
  body='<div class="dash navigation'+(compact?' compact':'')+'" style="'+style+wingStyle+'"><div class="dmap" style="'+windowStyle+'"></div>'
   +rails
   +wing('left',{label:m.unit,value:m.speed},m.ratio,m.ticks,m.danger)
   +wing('right',m.secondary,m.secondaryLevel,[],false)+stats+'</div>';
 }else if(skin==='race'){
  const deg=(ratio(m.ratio)*270).toFixed(1);
  body='<div class="dash race" data-speed-arc style="'+style+';--p:'+deg+'deg"><div class="ddial">'+speed+'</div>'
   +(m.secondary?'<div class="dpeak">'+esc(m.secondary.label)+' '+esc(m.secondary.value)+'</div>':'')+stats+'</div>';
 }else{
  body='<div class="dash '+(skin==='navigation'?'neon':skin)+'" style="'+style+'">'+speed
   +'<div class="dbar"><i data-speed-bar class="'+(m.danger?'danger':'')+'" style="width:'+(ratio(m.ratio)*100).toFixed(1)+'%"></i></div>'
   +stats+'</div>';
 }
 base.innerHTML=body;
 speedDisplay.bind(base,sportSpeedWriter,true);
 el.hidden=false;
}
let leanCalibrationActive=false;
function showLeanCalibration(message){
 const active=!document.hidden&&message?.active===true;
 if(active&&!leanCalibrationActive)clearFingers();
 leanCalibrationActive=active;
 const overlay=$('#leanCalibration');
 overlay.hidden=!active;
 if(!active)return;
 const progress=Number.isFinite(message.progress)?Math.min(1,Math.max(0,message.progress)):0;
 overlay.setAttribute('data-phase',message.phase||'');
 overlay.setAttribute('data-waiting',message.phase==='left'&&progress===0?'1':'0');
 overlay.setAttribute('data-reduce-motion',message.reduceMotion?'1':'0');
 const text=$('#leanCalibrationText');
 if(text.textContent!==message.text)text.textContent=message.text||'';
 $('#leanCalibrationProgress').style.transform='scaleX('+progress+')';
}
function onText(m){
 if(m.type==='leanCalibration'){showLeanCalibration(m);return}
 if(m.type==='readout'||m.type==='dashboard'){receiveReadout(m);return}
 if(m.type==='readoutSpeed'){receiveReadoutSpeed(m);return}
 if(m.type==='hello'){
  if(m.page!==PAGE_VERSION){location.reload();return}
  if(PERF[m.perf]){perfMode=m.perf;P=PERF[m.perf]}
  showTouches=!!m.showTouches;largeReadout=!!m.largeReadout;if(!largeReadout)receiveReadout(null);audioOffered=!!m.audio;ensureAudioPlayback();
  // Plain HTTP cannot run WebCodecs; offer the HTTPS page when RideDeck serves one.
  if(!canWebCodecs&&location.protocol==='http:'&&m.securePort>0){fastLink.href='/https-setup';fastLink.hidden=false}
  return}
 if(m.type==='pong'){
  if(typeof m.t0!=='number')return;
  const t3=nowUs(),rtt=t3-m.t0;
  if(rtt<=bestRtt*1.5||performance.now()-bestAt>30000){clockOffset=m.s-(m.t0+t3)/2;bestRtt=Math.min(rtt,bestRtt);bestAt=performance.now()}
  return}
 if(m.type==='status'){if(!fmt&&!shown)setStatus(m.text);return}
 if(m.type!=='format')return;
 if(m.page!==PAGE_VERSION){location.reload();return}
 fmt=m;
 refreshReadout();
 if(m.decoder==='webcodecs')configureWC(m);else formatMSE(m);
}
function ping(){if(ws&&ws.readyState===1)send({type:'ping',t0:nowUs()})}
setInterval(ping,1000);
function firstFrame(){
 if(!fmt||shown)return;shown=true;attempt=0;hold.hidden=true;clearTimeout(firstFrameTimer);
 setStatus(`CarPlay ${fmt.width}×${fmt.height} · ${fmt.fps} · ${fmt.name} · ${connectionProtocol}`,'ok');wake();
 if(useWebCodecs)ensureAudioPlayback();
}
function tryMSE(m,reason){
 if(!useWebCodecs||!canMSE||!MS.isTypeSupported('video/mp4; codecs="'+m.codec+'"'))return false;
 report('info',reason+'，切换兼容播放器');
 useWebCodecs=false;h265Ok=null;teardown();boot();
 probeH265().then(v=>{h265Ok=v;sendDisplay()});
 return true
}
function armFirstFrameTimer(m){
 clearTimeout(firstFrameTimer);
 firstFrameTimer=setTimeout(()=>{if(!shown){if(tryMSE(m,'低延迟首帧超时'))return;const hint=m.name==='H.265'?'，此浏览器可能不支持硬件 H.265，请改用 H.264':'';report('error',`首帧超时（${useWebCodecs?'WebCodecs':'MSE'}）`);restart('长时间没有画面'+hint,false)}},m.name==='H.265'?5000:8000);
}

// ---------- WebCodecs ----------
let decoder=null,wcConfig=null,wcWaiting=true,wcConfiguring=false,wcPending=[],ctx=null,wcDropped=0,framesDrawn=0,lastDrawAt=0,lastPacketAt=0;
let drawMs=0,drawCount=0,maxQueue=0;
// performance.now() of every chunk handed to the decoder and not yet output, oldest first.
let submitted=[],wcGeneration=0;
function b64(s){return Uint8Array.from(atob(s),c=>c.charCodeAt(0))}
function configureWC(m){
 const config={codec:m.codec,description:b64(m.description),hardwareAcceleration:'prefer-hardware',optimizeForLatency:true};
 teardownWC();const generation=wcGeneration;wcConfiguring=true;armFirstFrameTimer(m);setStatus(`正在解码 ${m.name}…`);
 VideoDecoder.isConfigSupported(config).then(r=>{
  if(generation!==wcGeneration)return;
  if(!r.supported)throw new Error(`不支持 ${m.codec}`);
  report('info',`${navigator.userAgent.slice(0,140)}；WebCodecs ${m.codec} 支持=true`);
  wcConfig=r.config||config;startDecoder();wcConfiguring=false;
  // Start from the newest keyframe that arrived while configuring; older frames are stale.
  let start=-1;wcPending.forEach((u,i)=>{if(u[0]===1)start=i});
  const queued=start<0?[]:wcPending.slice(start);wcPending=[];queued.forEach(onPacketWC);
 }).catch(e=>{
  if(generation!==wcGeneration)return;
  wcConfiguring=false;wcPending=[];
  if(tryMSE(m,'低延迟解码不可用'))return;
  report('error','WebCodecs 不可用：'+e.message);teardown();
  setStatus(m.name==='H.265'?'此浏览器无法播放 H.265。请在 RideDeck 改用 H.264 后重启 CarPlay。':'此浏览器无法解码当前 H.264。请试用 720P、30 FPS，或更新车机浏览器。','bad');
  retryTimer=setTimeout(()=>{retryTimer=0;boot()},15000);
 });
}
function startDecoder(){
 ctx=ctx||view.getContext('2d',{alpha:false});
 decoder=new VideoDecoder({
  output(frame){
   submitted.shift();
   // Draw at once: the compositor shows the newest canvas content at each refresh. Waiting for
   // requestAnimationFrame added a frame of latency and Safari throttles it, dropping frames.
   if(document.hidden){frame.close();wcDropped++;return}
   const t=performance.now();draw(frame);drawMs+=performance.now()-t;drawCount++;
  },
  error(e){report('error','WebCodecs 解码错误：'+e.message);recoverWC()}
 });
 decoder.configure(wcConfig);wcWaiting=true;submitted=[];
}
function draw(f){
 if(view.width!==f.displayWidth||view.height!==f.displayHeight){view.width=f.displayWidth;view.height=f.displayHeight}
 ctx.drawImage(f,0,0);videoStamp=f.timestamp;videoStampAt=performance.now();
 if(clockOffset!==null){const l=(nowUs()+clockOffset-f.timestamp)/1000;if(l>-50&&l<5000)latencies.push(l)}
 f.close();framesDrawn++;lastDrawAt=performance.now();firstFrame();
}
function onPacketWC(u){
 if(u.length<10)return;
 if(wcConfiguring){if(wcPending.length<180)wcPending.push(u);return}
 if(!decoder||decoder.state!=='configured')return;
 const key=u[0]===1,ts=packetTimestamp(u),data=u.subarray(9);
 lastPacketAt=performance.now();
 // A hidden page shows nothing: skip decoding and resume at a keyframe when it is visible again.
 if(document.hidden){wcWaiting=true;wcDropped++;return}
 maxQueue=Math.max(maxQueue,decoder.decodeQueueSize);
 if(wcWaiting){if(!key){wcDropped++;askKey('等待关键帧');return}wcWaiting=false}
 // A real backlog means this device decodes slower than it receives: skip to the next keyframe.
 // Judge by how long the oldest frame has waited, not by queue length: hardware decoders on
 // head units normally keep several frames in flight.
 const waited=submitted.length?performance.now()-submitted[0]:0;
 if(!key&&(waited>P.lagMs||submitted.length>P.queue)){wcWaiting=true;wcDropped++;submitted=[];askKey('解码积压');hitch('解码积压');return}
 try{decoder.decode(new EncodedVideoChunk({type:key?'key':'delta',timestamp:ts,data}));submitted.push(performance.now());bytesIn+=data.byteLength}
 catch(e){report('error','提交解码失败：'+e.message);recoverWC()}
}
function recoverWC(){
 if(!wcConfig)return;
 try{if(decoder&&decoder.state!=='closed')decoder.close()}catch(e){}
 startDecoder();askKey('解码器恢复');
}
function teardownWC(){
 wcGeneration++;
 try{if(decoder&&decoder.state!=='closed')decoder.close()}catch(e){}
 decoder=null;wcConfig=null;wcPending=[];wcConfiguring=false;
 // The canvas keeps the last picture while reconnecting.
}
// Packets keep arriving but nothing is drawn: the decoder is wedged.
setInterval(()=>{
 if(!useWebCodecs||!decoder||document.hidden||!shown)return;
 const now=performance.now();
 if(now-lastPacketAt<1000&&now-lastDrawAt>2000){report('info','WebCodecs 无输出，重建解码器');lastDrawAt=now;recoverWC()}
},500);

// ---------- MSE ----------
let media=null,source=null,objectURL='',mediaTag=null,mediaOpenTimer=0,queue=[],keyTimes=[],nextPts=0,frameSeconds=1/60;
let dropUntilKey=false,jumpOnKey=false,pendingJump=null,lastKeyAt=0,stallSince=0,lastTime=-1,lastQuality=null;
function bootMSE(then){
 try{
  const candidate=media=new MS();
  candidate.addEventListener('sourceopen',()=>{
   if(media!==candidate)return;
   clearTimeout(mediaOpenTimer);then()
  },{once:true});
  if(managedMSE){
   video.disableRemotePlayback=true;
   try{video.srcObject=candidate}catch(e){
    objectURL=URL.createObjectURL(candidate);
    mediaTag=document.createElement('source');mediaTag.type='video/mp4';mediaTag.src=objectURL;
    video.appendChild(mediaTag);video.load()
   }
   video.play().catch(e=>{
    if(media===candidate&&e.name==='NotAllowedError'&&video.paused)startPlayback.hidden=false
   });
   mediaOpenTimer=setTimeout(()=>{
    if(media===candidate&&video.paused)startPlayback.hidden=false
   },1500)
  }else{
   mediaOpenTimer=setTimeout(()=>restart('浏览器未能打开视频播放器'),5000);
   objectURL=URL.createObjectURL(candidate);video.src=objectURL
  }
 }catch(e){restart('无法启动视频播放器：'+e.message)}
}
startPlayback.onclick=()=>{
 if(!media||!video.paused)return;
 video.play().catch(e=>{
  if(!media||e.name==='AbortError')return;
  report('error','无法播放：'+e.message);
  setStatus('无法播放，请点「开始播放」重试','bad')
 })
};
function teardownMSE(){
 clearTimeout(mediaOpenTimer);
 startPlayback.hidden=true;
 source=null;queue=[];keyTimes=[];nextPts=0;dropUntilKey=false;jumpOnKey=false;pendingJump=null;stallSince=0;lastTime=-1;
 if(media){try{if(media.readyState==='open')media.endOfStream()}catch(e){}media=null}
 if(video.srcObject)video.srcObject=null;
 if(mediaTag){mediaTag.remove();mediaTag=null}
 if(objectURL){video.removeAttribute('src');try{video.load()}catch(e){}URL.revokeObjectURL(objectURL);objectURL=''}
}
function formatMSE(m){
 const mime=`video/mp4; codecs="${m.codec}"`,ok=MS.isTypeSupported(mime);
 report('info',`${navigator.userAgent.slice(0,140)}；MSE ${m.codec} 支持=${ok}`);
 if(!ok){
  report('error',`不支持 ${mime}`);holdFrame();teardown();
  setStatus(m.name==='H.265'?'此浏览器不支持 H.265。请在 RideDeck 改用 H.264 后重启 CarPlay。':'此浏览器不支持当前 H.264。请试用 720P、30 FPS，或更新车机浏览器。','bad');
  // Retry slowly: once the iPhone switches codec this page recovers by itself.
  if(!retryTimer)retryTimer=setTimeout(()=>{retryTimer=0;boot()},15000);return}
 try{source=media.addSourceBuffer(mime)}catch(e){restart('无法创建解码器：'+e.message);return}
 source.mode='sequence';frameSeconds=(m.duration||1500)/(m.timescale||90000);
 source.addEventListener('updateend',afterUpdate);
 source.addEventListener('error',()=>restart('解码缓冲区错误'));
 setStatus(`正在解码 ${m.name}…`);armFirstFrameTimer(m);
}
function onBinaryMSE(u){
 if(u.length<2)return;
 const timed=u[0]===4||u[0]===5;
 if(timed&&u.length<10)return;
 const kind=timed?u[0]-4:u[0],stamp=timed?packetTimestamp(u):null;
 if(dropUntilKey){if(kind===0)return;dropUntilKey=false}
 queue.push({kind,stamp,body:u.subarray(timed?9:1)});pump()}
function trim(force){
 const b=source.buffered;if(!b.length)return false;
 const start=b.start(0),now=video.currentTime;let cut=null;
 // Only cut up to a keyframe that stays in the buffer; everything after it decodes on its own.
 for(const k of keyTimes)if(k<=now-(force?0.05:1))cut=k;
 if(cut===null||cut-start<(force?0.1:4))return false;
 // Half a frame of margin: cut is a float sum and must never land past the IDR's own timestamp.
 source.remove(start,cut-frameSeconds/2);keyTimes=keyTimes.filter(k=>k>=cut);return true;
}
function pump(){
 if(!source||source.updating||!media||media.readyState!=='open')return;
 if(trim(false))return;
 const item=queue.shift();if(!item)return;
 try{
  source.appendBuffer(item.body);bytesIn+=item.body.byteLength;
  if(item.kind===1){keyTimes.push(nextPts);if(keyTimes.length>12)keyTimes.shift();lastKeyAt=performance.now();if(jumpOnKey){pendingJump=nextPts;jumpOnKey=false}}
  if(item.kind!==2){
   if(item.stamp!==null){
    mseAudioClock.set(Math.round(nextPts/frameSeconds),item.stamp);
    if(mseAudioClock.size>2400)mseAudioClock.delete(mseAudioClock.keys().next().value);
   }
   nextPts+=frameSeconds;
  }
 }catch(e){
  if(e.name==='QuotaExceededError'){
   queue.unshift(item);
   // Nothing safe to trim: drop to the next keyframe rather than append frames with missing references.
   if(!trim(true)){const i=queue.findIndex((x,n)=>n>0&&x.kind!==0);queue=i<0?[]:queue.slice(i);if(!queue.length)dropUntilKey=true;askKey('浏览器缓冲区已满');jumpOnKey=true}}
  else restart('写入解码器失败：'+e.message);
 }
}
function afterUpdate(){
 if(pendingJump!==null&&source&&source.buffered.length){const t=pendingJump;pendingJump=null;if(t>video.currentTime+0.1)video.currentTime=t+frameSeconds/2}
 if(video.paused)video.play().catch(e=>{if(managedMSE&&media&&e.name==='NotAllowedError')startPlayback.hidden=false});
 pump();
}
video.addEventListener('loadeddata',firstFrame);
video.addEventListener('playing',()=>{startPlayback.hidden=true;firstFrame();ensureAudioPlayback()});
video.addEventListener('error',()=>{
 if(useWebCodecs||!media)return;
 const e=video.error,codec=fmt?fmt.name:'视频';
 report('error',`${codec} 解码失败（${e?e.code:'?'} ${e&&e.message?e.message:''}）`);
 const hint=codec==='H.265'?'，可换浏览器或在 App 中改用 H.264':'，可换浏览器或调低分辨率和帧率';
 restart(`${codec} 解码失败${hint}`,false);
});
// Latency and stall control, 4 times per second.
setInterval(()=>{
 if(useWebCodecs||!source||!source.buffered.length)return;
 const b=source.buffered,end=b.end(b.length-1),now=video.currentTime,lag=end-now;
 if(now<b.start(0)-0.01){video.currentTime=b.start(0);return}
 const latest=keyTimes.length?keyTimes[keyTimes.length-1]:null;
 if(lag>P.jump){hitch('延迟过高');if(latest!==null&&latest>now+0.5)video.currentTime=latest+frameSeconds/2;else if(!jumpOnKey){jumpOnKey=true;askKey('延迟过高')}}
 video.playbackRate=lag>P.faster?1.5:lag>P.fast?1.15:1;
 // Playhead stuck although newer frames are buffered: the decoder is wedged.
 if(Math.abs(now-lastTime)<0.001&&lag>0.3&&!document.hidden){
  if(!stallSince)stallSince=performance.now();
  const stuck=performance.now()-stallSince;
  if(stuck>1500&&!jumpOnKey){video.play().catch(()=>{});jumpOnKey=true;askKey('播放停滞');hitch('播放停滞')}
  if(stuck>6000){stallSince=0;restart('播放停滞')}
 }else stallSince=0;
 lastTime=now;
 // CarPlay sends one IDR per session: ask for a fresh one now and then so old data can be trimmed.
 if(performance.now()-lastKeyAt>20000&&end-b.start(0)>25){lastKeyAt=performance.now();askKey('定期刷新缓冲')}
},250);

// ---------- stats ----------
let lastStatsAt=performance.now(),lastDrawn=0;
setInterval(()=>{
 const t=performance.now(),dt=(t-lastStatsAt)/1000;lastStatsAt=t;
 if(statsEl.hidden&&!debug){bytesIn=0;latencies=[];return}
 let lines;
 if(useWebCodecs){
  const sorted=latencies.slice().sort((a,b)=>a-b),p=q=>sorted.length?sorted[Math.min(sorted.length-1,Math.floor(q*sorted.length))].toFixed(0):'-';
  lines=[`${connectionProtocol} · ${fmt?fmt.name+' '+fmt.codec:'-'} · 性能 ${perfMode}`,`显示 ${((framesDrawn-lastDrawn)/dt).toFixed(0)} fps · 跳过 ${wcDropped} · 解码队列最大 ${maxQueue} · 卡顿 ${hitches.length}/30s`,
   `画面延迟 中位 ${p(0.5)} ms · P95 ${p(0.95)} ms · 绘制 ${drawCount?(drawMs/drawCount).toFixed(1):'-'} ms · RTT ${bestRtt<Infinity?(bestRtt/1000).toFixed(0):'-'} ms`,`码率 ${(bytesIn*8/dt/1e6).toFixed(1)} Mbps`];
  lastDrawn=framesDrawn;wcDropped=0;drawMs=0;drawCount=0;maxQueue=0;
 }else{
  const q=video.getVideoPlaybackQuality?video.getVideoPlaybackQuality():null;
  let fps='-',drop='-';if(q&&lastQuality){fps=((q.totalVideoFrames-lastQuality.totalVideoFrames)/dt).toFixed(0);drop=q.droppedVideoFrames-lastQuality.droppedVideoFrames}lastQuality=q;
  const b=source&&source.buffered.length?source.buffered:null,lag=b?Math.max(0,b.end(b.length-1)-video.currentTime):0,span=b?b.end(b.length-1)-b.start(0):0;
  lines=[`${connectionProtocol} · ${fmt?fmt.name+' '+fmt.codec:'-'} · 性能 ${perfMode}`,`显示 ${fps} fps · 丢帧 ${drop}`,`缓冲延迟 ${(lag*1000).toFixed(0)} ms · 倍速 ${video.playbackRate}`,`码率 ${(bytesIn*8/dt/1e6).toFixed(1)} Mbps · 缓存 ${span.toFixed(1)} s`];
 }
 const audio=audioStats();
 statsEl.textContent=lines.concat(audio).join('\n');bytesIn=0;latencies=[];
 // ?debug=1 mirrors the stats into the iPhone log every 5 s.
 if(debug&&++debugTick%5===0){
  report('info',lines.join(' | ')+` | 收=${received} 隐藏=${document.hidden}`);
  if(audio.length)report('info',audio.join(' | '));
 }
},1000);

// ---------- input ----------
const fingers=new Map();let nextFingerId=0;
function picture(){
 if(readoutWindow)return readoutWindow.full;
 const el=useWebCodecs?view:video,r=el.getBoundingClientRect();
 const vw=(useWebCodecs?view.width:video.videoWidth)||16,vh=(useWebCodecs?view.height:video.videoHeight)||9;
 const s=Math.min(r.width/vw,r.height/vh),w=vw*s,h=vh*s;return{x0:r.left+(r.width-w)/2,y0:r.top+(r.height-h)/2,w,h}
}
function clearFingers(){
 if(!fingers.size)return;
 fingers.forEach(f=>{if(f.dot)f.dot.remove()});fingers.clear();send({type:'touches',points:[]});
}
function sendFingers(){
 const p=picture(),visible=readoutWindow?readoutWindow.clip:p,points=[];
 const clamp=(value,min,max)=>Math.max(min,Math.min(max,value));
 if(!p.w||!p.h)return;
 for(const f of fingers.values())points.push({id:f.id,
  x:clamp((clamp(f.cx,visible.x0,visible.x0+visible.w)-p.x0)/p.w,0,1),
  y:clamp((clamp(f.cy,visible.y0,visible.y0+visible.h)-p.y0)/p.h,0,1)});
 send({type:'touches',points});
}
touchLayer.addEventListener('pointerdown',e=>{
 if(leanCalibrationActive||fingers.size>=10||(!readoutWindow&&lastReadout?.skin==='sport'))return;
 if(readoutWindow){
  const r=readoutWindow.clip;
  if(!shown||!r.w||!r.h||e.clientX<r.x0||e.clientX>r.x0+r.w||e.clientY<r.y0||e.clientY>r.y0+r.h)return;
 }
 try{touchLayer.setPointerCapture(e.pointerId)}catch(_){}
 const f={id:nextFingerId,cx:e.clientX,cy:e.clientY,dot:null};nextFingerId=(nextFingerId+1)&255;
 if(showTouches){f.dot=document.createElement('div');f.dot.className='tp';document.body.appendChild(f.dot);moveDot(f)}
 fingers.set(e.pointerId,f);
 sendFingers();e.preventDefault();wake();
});
function moveDot(f){if(f.dot){f.dot.style.left=f.cx+'px';f.dot.style.top=f.cy+'px'}}
touchLayer.addEventListener('pointermove',e=>{const f=fingers.get(e.pointerId);if(!f)return;f.cx=e.clientX;f.cy=e.clientY;moveDot(f);sendFingers()});
function lift(e){const f=fingers.get(e.pointerId);if(!f)return;if(f.dot)f.dot.remove();fingers.delete(e.pointerId);sendFingers()}
['pointerup','pointercancel','lostpointercapture'].forEach(n=>touchLayer.addEventListener(n,lift));
touchLayer.addEventListener('contextmenu',e=>e.preventDefault());
document.addEventListener('mousemove',wake);
document.addEventListener('visibilitychange',()=>{
 if(document.hidden)clearAudio();
 ensureAudioPlayback();
 if(document.hidden){clearFingers();suspendReadoutSpeed();speedDisplay.reset()}
 else refreshReadout();
 if(document.hidden)showLeanCalibration(null);
 send({type:'readoutVisibility',visible:!document.hidden});
 if(!document.hidden&&useWebCodecs&&decoder){wcWaiting=true;askKey('页面回到前台')}
});
$('#mapSidebar').onclick=()=>{restoreSidebar=!restoreSidebar;refreshReadout();wake()};
$('#full').onclick=()=>{const d=document.documentElement;(d.requestFullscreen||d.webkitRequestFullscreen||(()=>{})).call(d)};
function isFullscreen(){return !!(document.fullscreenElement||document.webkitFullscreenElement)}
function fullscreenChanged(){document.body.classList.toggle('fullscreen',isFullscreen());wake()}
document.addEventListener('fullscreenchange',fullscreenChanged);
document.addEventListener('webkitfullscreenchange',fullscreenChanged);
$('#statsButton').onclick=()=>{statsEl.hidden=!statsEl.hidden;preference('localStorage','carplays.stats',statsEl.hidden?'0':'1')};
if(preference('localStorage','carplays.stats')==='1'||debug)statsEl.hidden=false;
if(!canWebCodecs&&location.protocol==='https:')report('info','HTTPS 页面但浏览器没有 WebCodecs，使用 MSE');

// ---------- screen report ----------
// Pixel size, refresh rate and hardware H.265 support, so RideDeck can size CarPlay to this
// screen. Sent on connect and again when the window settles after a resize (fullscreen, split).
let refreshHz=0,h265Ok=null,resizeTimer=0;
function measureRefresh(){
 if(document.hidden)return;let n=0,t0=0;
 const step=t=>{if(!t0)t0=t;n++;if(t-t0<1000){requestAnimationFrame(step);return}
  refreshHz=Math.round((n-1)*1000/(t-t0));sendDisplay()};
 requestAnimationFrame(step);
}
async function probeH265(){
 const c='hvc1.1.6.L123.B0';
 try{if(useWebCodecs&&typeof VideoDecoder.isConfigSupported==='function'){const r=await VideoDecoder.isConfigSupported({codec:c,hardwareAcceleration:'prefer-hardware'});if(r.supported)return true}}catch(e){}
 try{return !!(MS&&MS.isTypeSupported(`video/mp4; codecs="${c}"`))}catch(e){return false}
}
function sendDisplay(){
 if(!receiverReady||!ws||ws.readyState!==1||h265Ok===null)return;
 const dpr=window.devicePixelRatio||1;
 send({type:'display',w:Math.round(innerWidth*dpr),h:Math.round(innerHeight*dpr),dpr,
  sw:Math.round(screen.width*dpr),sh:Math.round(screen.height*dpr),hz:refreshHz,h265:h265Ok,
  fullscreen:isFullscreen(),ua:navigator.userAgent.slice(0,160)});
}
probeH265().then(v=>{h265Ok=v;sendDisplay()});
measureRefresh();
window.addEventListener('resize',()=>{if(lastReadout)refreshReadout();clearTimeout(resizeTimer);resizeTimer=setTimeout(sendDisplay,1500)});
boot();
</script></body></html>
"""#)
}
