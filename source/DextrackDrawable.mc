// Draws the watch face: weather and battery at the top, the current glucose
// level and its change rate, the last hour of readings, and the time and
// date.
//
// The layout is for the 240x240 round screen of fenix 7S Pro. Positions below
// are in pixels.

using Toybox.Application;
using Toybox.Background;
using Toybox.Graphics;
using Toybox.Lang;
using Toybox.Math;
using Toybox.System;
using Toybox.Time;
using Toybox.Time.Gregorian;
using Toybox.WatchUi;
using Toybox.Weather;

// Store one hour of readings, one reading every 5 minutes.
(:background)
const NUM_BGS = 12;

// A reading this old or older is stale: it's never shown, and its age is
// shown in orange.
const STALE_SECS = 10 * 60;

// Glucose levels (mg/dL) of the graph lines. Readings below `BG_LOW` and above
// `BG_HIGH` are shown in color.
const BG_LOW = 80;
const BG_MID = 140;
const BG_HIGH = 200;

// Glucose range (mg/dL) of the graph. Readings outside of the range are drawn
// at the top or bottom edge.
const GRAPH_MIN_BG = 40;
const GRAPH_MAX_BG = 260;

// Graph area: the last hour of readings, the latest on the right.
const GRAPH_X = 20;
const GRAPH_Y = 122;
const GRAPH_W = 200;
const GRAPH_H = 46;

// Vertical positions.
const STATUS_CENTER_Y = 25;
const BG_BASELINE_Y = 88;
// A message shown in place of the glucose level is centered between these,
// below the status row and above the caption.
const MESSAGE_TOP_Y = 40;
const MESSAGE_BOTTOM_Y = 96;
const CAPTION_CENTER_Y = 108;
const TIME_BASELINE_Y = 213;
const DATE_CENTER_Y = 225;

// The glucose level and the change rate are drawn in the largest of these font
// sizes that fits in the screen's width at the row's height.
const BG_FONT_SIZES = [64, 60, 56, 52, 48];

// A message shown in place of the glucose level is drawn in the largest of
// these font sizes that fits, on one line or broken into two.
const MESSAGE_FONT_SIZES = [40, 36, 32, 28, 24, 20];

// The time is drawn in the largest of these font sizes that fits between the
// graph and the date.
const TIME_FONT_SIZES = [60, 56, 54, 52, 50];

// Minimum space between the graph and the top of the time's digits.
const TIME_GAP = 4;

// Keep the glucose row and the time this far from the screen's edge.
const EDGE_MARGIN = 4;

// Separator line between the glucose level and the change rate.
const SEPARATOR_GAP = 8;
const SEPARATOR_WIDTH = 2;

// Height of digits relative to the font's ascent, in Roboto.
const DIGIT_HEIGHT_RATIO = 0.77;

// The display has 64 colors: each channel is one of 0x00, 0x55, 0xAA, 0xFF.
const COLOR_PRIMARY = 0xFFFFFF;
const COLOR_SECONDARY = 0xAAAAAA;
const COLOR_BG_LOW = 0xFF5555;
const COLOR_BG_HIGH = 0x00AAFF;
const COLOR_WARNING = 0xFFAA00;
const COLOR_TARGET_BAND = 0x005500;
const COLOR_LOW_BATTERY = 0xFF5555;

// Battery level (%) at and below which the battery is shown in red.
const LOW_BATTERY = 20;

// Weather icons are drawn on a 16x14 grid, scaled by this.
const ICON_SCALE = 1.25;

// Weather icons.
const ICON_SUN = 0;
const ICON_PARTLY_CLOUDY = 1;
const ICON_CLOUD = 2;
const ICON_RAIN = 3;
const ICON_SNOW = 4;
const ICON_STORM = 5;
const ICON_FOG = 6;

class DextrackDrawable extends WatchUi.Drawable {
    private var m_weekResourceArray as Lang.Array<Lang.ResourceId>;

    // Current glucose level and its change rate, in `BG_FONT_SIZES`.
    private var bgFonts as Lang.Array<Graphics.FontType>;
    // Message shown in place of the glucose level, in `MESSAGE_FONT_SIZES`.
    private var messageFonts as Lang.Array<Graphics.FontType>;
    // Time, in `TIME_FONT_SIZES`.
    private var timeFonts as Lang.Array<Graphics.FontType>;
    // Weather, battery, reading age and next update, and the unit of the
    // change rate.
    private var mediumFont as Graphics.FontType;
    // Date.
    private var smallFont as Graphics.FontType;

    // The caption's status text and color from the last `draw`, and the
    // countdown to the next update drawn last. `onPartialUpdate` uses these to
    // redraw the caption when the countdown changes.
    private var captionStatus as Lang.String = "";
    private var captionStatusColor as Lang.Number = COLOR_SECONDARY;
    private var captionNext as Lang.String = "";

    function initialize(params) {
        Drawable.initialize(params);

        m_weekResourceArray = [
            Rez.Strings.Sun,
            Rez.Strings.Mon,
            Rez.Strings.Tue,
            Rez.Strings.Wed,
            Rez.Strings.Thu,
            Rez.Strings.Fri,
            Rez.Strings.Sat
        ];

        bgFonts = [];
        for (var i = 0; i < BG_FONT_SIZES.size(); i += 1) {
            bgFonts.add(loadFont(BG_FONT_SIZES[i], Graphics.FONT_NUMBER_HOT));
        }
        messageFonts = [];
        for (var i = 0; i < MESSAGE_FONT_SIZES.size(); i += 1) {
            messageFonts.add(loadFont(MESSAGE_FONT_SIZES[i], Graphics.FONT_MEDIUM));
        }
        timeFonts = [];
        for (var i = 0; i < TIME_FONT_SIZES.size(); i += 1) {
            timeFonts.add(loadFont(TIME_FONT_SIZES[i], Graphics.FONT_NUMBER_HOT));
        }
        mediumFont = loadFont(20, Graphics.FONT_SMALL);
        smallFont = loadFont(15, Graphics.FONT_XTINY);
    }

    // Roboto Condensed Bold at the given pixel size, or the fallback system
    // font if the device doesn't have scalable fonts.
    private function loadFont(size as Lang.Number, fallback as Graphics.FontDefinition) as Graphics.FontType {
        if (Graphics has :getVectorFont) {
            var font = Graphics.getVectorFont({:face => "RobotoCondensedBold", :size => size});
            if (font != null) {
                return font;
            }
        }
        return fallback;
    }

    function draw(dc as Graphics.Dc) as Void {
        dc.clearClip();
        dc.setColor(COLOR_PRIMARY, Graphics.COLOR_BLACK);
        dc.clear();
        if (dc has :setAntiAlias) {
            dc.setAntiAlias(true);
        }

        var app = Application.getApp();
        var bgs = app.getProperty(PROP_BGS) as Lang.Array?;
        var errMsg = app.getProperty(PROP_ERROR_MSG);
        var nowSecs = Time.now().value();

        // `bgs` is ordered from older to newer, and has `null`s for missing
        // readings at the start.
        var last = null;
        var prev = null;
        if (bgs != null && bgs.size() > 0) {
            last = bgs[bgs.size() - 1];
            if (bgs.size() > 1) {
                prev = bgs[bgs.size() - 2];
            }
        }

        var lastAgeSecs = null;
        if (last != null) {
            lastAgeSecs = nowSecs - last["ts"] / 1000;
        }
        var stale = lastAgeSecs == null || lastAgeSecs >= STALE_SECS;

        drawStatusRow(dc);
        // Show the last reading only when it's recent and the last update
        // didn't fail. Otherwise say why it's not shown. The caption shows
        // how old the reading is in both cases.
        if (errMsg != null) {
            // The error, or what the watch face is doing, from the last
            // update.
            drawMessage(dc, errMsg.toString());
        } else if (last == null) {
            drawMessage(dc, "No data");
        } else if (stale) {
            drawMessage(dc, "REQ. RECENT DATA");
        } else {
            drawGlucose(dc, last, prev);
        }
        drawCaption(dc, last, lastAgeSecs, stale, nowSecs);
        drawGraph(dc, bgs, nowSecs, stale);
        drawTimeAndDate(dc);
    }

    // Called every second in low power mode. Redraws the caption when the
    // countdown to the next update changes, so that the last minute before an
    // update counts down in seconds.
    function onPartialUpdate(dc as Graphics.Dc) as Void {
        var next = nextUpdateText(Time.now().value());
        if (next.equals(captionNext)) {
            return;
        }

        dc.setClip(0, CAPTION_CENTER_Y - 12, dc.getWidth(), 24);
        dc.setColor(COLOR_PRIMARY, Graphics.COLOR_BLACK);
        dc.clear();
        if (dc has :setAntiAlias) {
            dc.setAntiAlias(true);
        }
        drawCaptionText(dc, next);
        dc.clearClip();
    }

    ////////////////////////////////////////////////////////////////////////////
    // Weather and battery
    ////////////////////////////////////////////////////////////////////////////

    private function drawStatusRow(dc as Graphics.Dc) as Void {
        var iconWidth = 16 * ICON_SCALE;

        var battery = System.getSystemStats().battery;
        var batteryText = battery.toNumber().toString() + "%";
        var batteryWidth = 20 + 4 + dc.getTextWidthInPixels(batteryText, mediumFont);

        var weather = currentWeather();
        var weatherWidth = 0;
        if (weather != null) {
            weatherWidth = dc.getTextWidthInPixels(weather[1], mediumFont);
            if (weather[0] != null) {
                weatherWidth += iconWidth + 4;
            }
        }

        var totalWidth = batteryWidth;
        if (weatherWidth > 0) {
            totalWidth += weatherWidth + 16;
        }
        var x = (dc.getWidth() - totalWidth) / 2;

        if (weather != null) {
            dc.setColor(COLOR_SECONDARY, Graphics.COLOR_TRANSPARENT);
            if (weather[0] != null) {
                drawWeatherIcon(dc, x, STATUS_CENTER_Y - 7 * ICON_SCALE, weather[0]);
                x += iconWidth + 4;
            }
            dc.drawText(x, STATUS_CENTER_Y, mediumFont, weather[1],
                Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
            x += dc.getTextWidthInPixels(weather[1], mediumFont) + 16;
        }

        if (battery <= LOW_BATTERY) {
            dc.setColor(COLOR_LOW_BATTERY, Graphics.COLOR_TRANSPARENT);
        } else {
            dc.setColor(COLOR_SECONDARY, Graphics.COLOR_TRANSPARENT);
        }
        var glyphY = STATUS_CENTER_Y - 5;
        dc.setPenWidth(1);
        dc.drawRectangle(x, glyphY, 18, 10);
        dc.fillRectangle(x + 2, glyphY + 2, Math.round(battery * 14 / 100.0).toNumber(), 6);
        dc.fillRectangle(x + 18, glyphY + 3, 2, 4);
        dc.drawText(x + 20 + 4, STATUS_CENTER_Y, mediumFont, batteryText,
            Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    // Returns `[icon, temperature text]`, or `null` when weather is not
    // available. `icon` is one of `ICON_*`, or `null` for unknown conditions.
    private function currentWeather() as Lang.Array? {
        if (!(Toybox has :Weather)) {
            return null;
        }

        var conditions = Weather.getCurrentConditions();
        if (conditions == null || conditions.temperature == null) {
            return null;
        }

        // Always in Celsius.
        var temperature = conditions.temperature.toFloat();
        if (System.getDeviceSettings().temperatureUnits == System.UNIT_STATUTE) {
            temperature = temperature * 9.0 / 5.0 + 32.0;
        }

        return [
            weatherIcon(conditions.condition),
            Math.round(temperature).toNumber().toString() + "°"
        ];
    }

    private function weatherIcon(condition) as Lang.Number? {
        if (condition == null) {
            return null;
        }

        var sun = [
            Weather.CONDITION_CLEAR,
            Weather.CONDITION_MOSTLY_CLEAR,
            Weather.CONDITION_FAIR
        ];
        var partlyCloudy = [
            Weather.CONDITION_PARTLY_CLOUDY,
            Weather.CONDITION_PARTLY_CLEAR,
            Weather.CONDITION_THIN_CLOUDS
        ];
        var cloud = [
            Weather.CONDITION_MOSTLY_CLOUDY,
            Weather.CONDITION_CLOUDY,
            Weather.CONDITION_WINDY
        ];
        var rain = [
            Weather.CONDITION_RAIN,
            Weather.CONDITION_SCATTERED_SHOWERS,
            Weather.CONDITION_UNKNOWN_PRECIPITATION,
            Weather.CONDITION_LIGHT_RAIN,
            Weather.CONDITION_HEAVY_RAIN,
            Weather.CONDITION_LIGHT_SHOWERS,
            Weather.CONDITION_SHOWERS,
            Weather.CONDITION_HEAVY_SHOWERS,
            Weather.CONDITION_CHANCE_OF_SHOWERS,
            Weather.CONDITION_DRIZZLE,
            Weather.CONDITION_CLOUDY_CHANCE_OF_RAIN,
            Weather.CONDITION_FREEZING_RAIN
        ];
        var snow = [
            Weather.CONDITION_SNOW,
            Weather.CONDITION_WINTRY_MIX,
            Weather.CONDITION_HAIL,
            Weather.CONDITION_LIGHT_SNOW,
            Weather.CONDITION_HEAVY_SNOW,
            Weather.CONDITION_LIGHT_RAIN_SNOW,
            Weather.CONDITION_HEAVY_RAIN_SNOW,
            Weather.CONDITION_RAIN_SNOW,
            Weather.CONDITION_ICE,
            Weather.CONDITION_CHANCE_OF_SNOW,
            Weather.CONDITION_CHANCE_OF_RAIN_SNOW,
            Weather.CONDITION_CLOUDY_CHANCE_OF_SNOW,
            Weather.CONDITION_CLOUDY_CHANCE_OF_RAIN_SNOW,
            Weather.CONDITION_FLURRIES,
            Weather.CONDITION_SLEET,
            Weather.CONDITION_ICE_SNOW
        ];
        var storm = [
            Weather.CONDITION_THUNDERSTORMS,
            Weather.CONDITION_SCATTERED_THUNDERSTORMS,
            Weather.CONDITION_CHANCE_OF_THUNDERSTORMS,
            Weather.CONDITION_TORNADO,
            Weather.CONDITION_SQUALL,
            Weather.CONDITION_HURRICANE,
            Weather.CONDITION_TROPICAL_STORM
        ];
        var fog = [
            Weather.CONDITION_FOG,
            Weather.CONDITION_HAZY,
            Weather.CONDITION_MIST,
            Weather.CONDITION_DUST,
            Weather.CONDITION_SMOKE,
            Weather.CONDITION_SAND,
            Weather.CONDITION_SANDSTORM,
            Weather.CONDITION_VOLCANIC_ASH,
            Weather.CONDITION_HAZE
        ];

        if (sun.indexOf(condition) != -1) {
            return ICON_SUN;
        } else if (partlyCloudy.indexOf(condition) != -1) {
            return ICON_PARTLY_CLOUDY;
        } else if (cloud.indexOf(condition) != -1) {
            return ICON_CLOUD;
        } else if (rain.indexOf(condition) != -1) {
            return ICON_RAIN;
        } else if (snow.indexOf(condition) != -1) {
            return ICON_SNOW;
        } else if (storm.indexOf(condition) != -1) {
            return ICON_STORM;
        } else if (fog.indexOf(condition) != -1) {
            return ICON_FOG;
        }
        return null;
    }

    // Draws a weather icon with top left corner at (x, y), in the current
    // color. The icon is on a 16x14 grid scaled by `ICON_SCALE`.
    private function drawWeatherIcon(dc as Graphics.Dc, x as Lang.Numeric, y as Lang.Numeric, icon as Lang.Number) as Void {
        var s = ICON_SCALE;
        dc.setPenWidth(2);
        if (icon == ICON_SUN) {
            drawSun(dc, x + 8 * s, y + 7 * s, 3 * s, 7 * s);
        } else if (icon == ICON_PARTLY_CLOUDY) {
            drawSun(dc, x + 6 * s, y + 5 * s, 3 * s, 0);
            // Cut the cloud out of the sun.
            dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_TRANSPARENT);
            drawCloud(dc, x + 2 * s, y + 3 * s, 1);
            dc.setColor(COLOR_SECONDARY, Graphics.COLOR_TRANSPARENT);
            drawCloud(dc, x + 2 * s, y + 3 * s, 0);
        } else if (icon == ICON_CLOUD) {
            drawCloud(dc, x, y + 1 * s, 0);
        } else if (icon == ICON_FOG) {
            dc.fillRectangle(x + 2 * s, y + 3 * s, 12 * s, 2);
            dc.fillRectangle(x + 3 * s, y + 7 * s, 10 * s, 2);
            dc.fillRectangle(x + 2 * s, y + 11 * s, 12 * s, 2);
        } else {
            // Precipitation: a cloud with rain, snow, or lightning below.
            drawCloud(dc, x, y - 2 * s, 0);
            if (icon == ICON_RAIN) {
                for (var i = 0; i < 3; i += 1) {
                    var dropX = x + (5 + 4 * i) * s;
                    dc.drawLine(dropX, y + 11 * s, dropX - 1 * s, y + 14 * s);
                }
            } else if (icon == ICON_SNOW) {
                for (var i = 0; i < 3; i += 1) {
                    dc.fillRectangle(x + (4 + 4 * i) * s, y + (11 + (i % 2)) * s, 2 * s, 2 * s);
                }
            } else {
                dc.fillPolygon([
                    [x + 9 * s, y + 9 * s],
                    [x + 6 * s, y + 13 * s],
                    [x + 8 * s, y + 13 * s],
                    [x + 7 * s, y + 16 * s],
                    [x + 11 * s, y + 11 * s],
                    [x + 9 * s, y + 11 * s],
                    [x + 10 * s, y + 9 * s]
                ]);
            }
        }
        dc.setPenWidth(1);
    }

    // Draws a cloud on a 16x12 grid scaled by `ICON_SCALE`, with top left
    // corner at (x, y), made `grow` pixels larger on each side.
    private function drawCloud(dc as Graphics.Dc, x as Lang.Numeric, y as Lang.Numeric, grow as Lang.Number) as Void {
        var s = ICON_SCALE;
        dc.fillCircle(x + 5 * s, y + 7 * s, 3 * s + grow);
        dc.fillCircle(x + 9 * s, y + 5 * s, 4 * s + grow);
        dc.fillCircle(x + 12 * s, y + 7 * s, 3 * s + grow);
        dc.fillRectangle(x + 5 * s - grow, y + 7 * s, 7 * s + 2 * grow, 4 * s + grow);
    }

    // Draws a sun centered at (cx, cy) with radius `r`, and 8 rays ending
    // `rayEnd` pixels from the center (no rays when `rayEnd` is 0).
    private function drawSun(dc as Graphics.Dc, cx as Lang.Numeric, cy as Lang.Numeric, r as Lang.Numeric, rayEnd as Lang.Numeric) as Void {
        dc.fillCircle(cx, cy, r);
        if (rayEnd == 0) {
            return;
        }
        for (var i = 0; i < 8; i += 1) {
            var angle = i * Math.PI / 4;
            var dx = Math.cos(angle);
            var dy = Math.sin(angle);
            dc.drawLine(
                cx + dx * (r + 2), cy + dy * (r + 2),
                cx + dx * rayEnd, cy + dy * rayEnd);
        }
    }

    ////////////////////////////////////////////////////////////////////////////
    // Current glucose and change rate
    ////////////////////////////////////////////////////////////////////////////

    // Draws the last reading, which is recent, and the change rate since the
    // reading before it.
    private function drawGlucose(dc as Graphics.Dc, last, prev) as Void {
        var bgText = (last["bg"] as Lang.Number).toString();
        var color = colorForBg(last["bg"]);

        // Change rate between the last two readings, per minute.
        var rateText = null;
        if (prev != null) {
            var dtSecs = (last["ts"] - prev["ts"]) / 1000;
            if (dtSecs > 0) {
                var rate = ((last["bg"] - prev["bg"]).toDouble() * 60.0) / dtSecs.toDouble();
                rateText = formatRate(rate);
            }
        }

        // The glucose level and the change rate are the same size, as large as
        // fits, centered together with a separator line between them. The
        // unit of the rate is smaller.
        var unitWidth = dc.getTextWidthInPixels("/m", mediumFont);
        var font = bgFonts[bgFonts.size() - 1];
        for (var i = 0; i < bgFonts.size(); i += 1) {
            var candidate = bgFonts[i];
            var digitTopY = BG_BASELINE_Y - digitHeight(candidate);
            var rowWidth = glucoseRowWidth(dc, candidate, bgText, rateText, unitWidth);
            if (rowWidth <= screenWidthAt(dc, digitTopY) - 2 * EDGE_MARGIN) {
                font = candidate;
                break;
            }
        }

        var bgWidth = dc.getTextWidthInPixels(bgText, font);
        var x = (dc.getWidth() - glucoseRowWidth(dc, font, bgText, rateText, unitWidth)) / 2;

        dc.setColor(color, Graphics.COLOR_TRANSPARENT);
        drawTextOnBaseline(dc, x, BG_BASELINE_Y, font, bgText);

        if (rateText != null) {
            // Separator: three quarters of the height of the digits, centered
            // on them.
            var height = digitHeight(font);
            var separatorX = x + bgWidth + SEPARATOR_GAP;
            dc.setColor(COLOR_SECONDARY, Graphics.COLOR_TRANSPARENT);
            dc.fillRectangle(separatorX, BG_BASELINE_Y - height * 7 / 8, SEPARATOR_WIDTH, height * 3 / 4);

            var rateX = separatorX + SEPARATOR_WIDTH + SEPARATOR_GAP;
            var rateWidth = dc.getTextWidthInPixels(rateText, font);
            dc.setColor(color, Graphics.COLOR_TRANSPARENT);
            drawTextOnBaseline(dc, rateX, BG_BASELINE_Y, font, rateText);
            drawTextOnBaseline(dc, rateX + rateWidth + 1, BG_BASELINE_Y, mediumFont, "/m");
        }
    }

    // Width of the glucose level in `font`, plus the separator and the change
    // rate when there's a change rate.
    private function glucoseRowWidth(dc as Graphics.Dc, font as Graphics.FontType, bgText as Lang.String, rateText as Lang.String?, unitWidth as Lang.Number) as Lang.Number {
        var width = dc.getTextWidthInPixels(bgText, font);
        if (rateText != null) {
            width += SEPARATOR_GAP * 2 + SEPARATOR_WIDTH + dc.getTextWidthInPixels(rateText, font) + 1 + unitWidth;
        }
        return width;
    }

    // Approximate height of digits in `font`.
    private function digitHeight(font as Graphics.FontType) as Lang.Number {
        return (Graphics.getFontAscent(font) * DIGIT_HEIGHT_RATIO).toNumber();
    }

    // Width of the round screen at height `y`.
    private function screenWidthAt(dc as Graphics.Dc, y as Lang.Numeric) as Lang.Number {
        var r = dc.getWidth() / 2.0;
        var dy = r - y;
        if (dy >= r || dy <= -r) {
            return 0;
        }
        return (2 * Math.sqrt(r * r - dy * dy)).toNumber();
    }

    // Formats a change rate with one decimal and a sign, e.g. "+1.2", "-0.3".
    private function formatRate(rate as Lang.Double) as Lang.String {
        var tenths = Math.round(rate * 10.0).toNumber();
        if (tenths == 0) {
            return "0.0";
        }
        var sign = tenths > 0 ? "+" : "-";
        var abs = tenths.abs();
        return sign + (abs / 10).toString() + "." + (abs % 10).toString();
    }

    ////////////////////////////////////////////////////////////////////////////
    // Message in place of the glucose level
    ////////////////////////////////////////////////////////////////////////////

    // Draws `msg` in orange in place of the glucose level, as large as fits, on
    // one line or broken into two at a space.
    private function drawMessage(dc as Graphics.Dc, msg as Lang.String) as Void {
        var font = messageFonts[messageFonts.size() - 1];
        var lines = splitMessage(dc, font, msg);
        for (var i = 0; i < messageFonts.size(); i += 1) {
            var candidate = messageFonts[i];
            var candidateLines = [msg];
            if (!messageFits(dc, candidate, candidateLines)) {
                candidateLines = splitMessage(dc, candidate, msg);
            }
            if (messageFits(dc, candidate, candidateLines)) {
                font = candidate;
                lines = candidateLines;
                break;
            }
        }

        var capTopY = messageTopY(font, lines.size());
        var capHeight = digitHeight(font);
        var lineHeight = Graphics.getFontHeight(font);
        dc.setColor(COLOR_WARNING, Graphics.COLOR_TRANSPARENT);
        for (var i = 0; i < lines.size(); i += 1) {
            var x = (dc.getWidth() - dc.getTextWidthInPixels(lines[i], font)) / 2;
            drawTextOnBaseline(dc, x, capTopY + i * lineHeight + capHeight, font, lines[i]);
        }
    }

    // Whether `lines` in `font` fit between `MESSAGE_TOP_Y` and
    // `MESSAGE_BOTTOM_Y`, and in the round screen's width.
    private function messageFits(dc as Graphics.Dc, font as Graphics.FontType, lines as Lang.Array<Lang.String>) as Lang.Boolean {
        var capHeight = digitHeight(font);
        var lineHeight = Graphics.getFontHeight(font);
        if (capHeight + (lines.size() - 1) * lineHeight > MESSAGE_BOTTOM_Y - MESSAGE_TOP_Y) {
            return false;
        }

        // The lines are above the screen's center, so they're narrowest at the
        // top of their capital letters.
        var capTopY = messageTopY(font, lines.size());
        for (var i = 0; i < lines.size(); i += 1) {
            var width = dc.getTextWidthInPixels(lines[i], font);
            if (width > screenWidthAt(dc, capTopY + i * lineHeight) - 2 * EDGE_MARGIN) {
                return false;
            }
        }
        return true;
    }

    // Top of the capital letters of the first of `numLines` lines of a message
    // in `font`, centered between `MESSAGE_TOP_Y` and `MESSAGE_BOTTOM_Y`.
    private function messageTopY(font as Graphics.FontType, numLines as Lang.Number) as Lang.Number {
        var height = digitHeight(font) + (numLines - 1) * Graphics.getFontHeight(font);
        return (MESSAGE_TOP_Y + MESSAGE_BOTTOM_Y - height) / 2;
    }

    // `msg` broken into two lines at the space that makes the wider line the
    // narrowest in `font`, or `[msg]` when it has no spaces.
    private function splitMessage(dc as Graphics.Dc, font as Graphics.FontType, msg as Lang.String) as Lang.Array<Lang.String> {
        var best = [msg];
        var bestWidth = null;
        var chars = msg.toCharArray();
        for (var i = 0; i < chars.size(); i += 1) {
            if (chars[i] != ' ') {
                continue;
            }
            var first = msg.substring(0, i) as Lang.String;
            var second = msg.substring(i + 1, msg.length()) as Lang.String;
            var width = dc.getTextWidthInPixels(first, font);
            var secondWidth = dc.getTextWidthInPixels(second, font);
            if (secondWidth > width) {
                width = secondWidth;
            }
            if (bestWidth == null || width < bestWidth) {
                best = [first, second];
                bestWidth = width;
            }
        }
        return best;
    }

    ////////////////////////////////////////////////////////////////////////////
    // Caption
    ////////////////////////////////////////////////////////////////////////////

    // Draws the line below the glucose level: how old the last reading is, and
    // when the next update will be.
    private function drawCaption(dc as Graphics.Dc, last, lastAgeSecs, stale as Lang.Boolean, nowSecs as Lang.Number) as Void {
        captionStatus = "";
        if (last != null) {
            captionStatus = formatDuration(lastAgeSecs) + " ago";
        }
        captionStatusColor = stale ? COLOR_WARNING : COLOR_SECONDARY;
        drawCaptionText(dc, nextUpdateText(nowSecs));
    }

    // When the next update will be: "next in 3m", "next in 42s", or
    // "updating". Empty when no update is scheduled.
    private function nextUpdateText(nowSecs as Lang.Number) as Lang.String {
        var nextEventTime = Background.getTemporalEventRegisteredTime();
        if (!(nextEventTime instanceof Time.Moment)) {
            return "";
        }

        var secsLeft = nextEventTime.value() - nowSecs;
        if (secsLeft <= 0) {
            return "updating";
        } else if (secsLeft < 60) {
            return "next in " + secsLeft.toString() + "s";
        }
        return "next in " + ((secsLeft + 59) / 60).toString() + "m";
    }

    // Draws `captionStatus` followed by `next`, centered, with a separator
    // between them when there are both.
    private function drawCaptionText(dc as Graphics.Dc, next as Lang.String) as Void {
        captionNext = next;

        if (captionStatus.length() > 0 && next.length() > 0) {
            next = " · " + next;
        }
        var statusWidth = dc.getTextWidthInPixels(captionStatus, mediumFont);
        var nextWidth = dc.getTextWidthInPixels(next, mediumFont);
        var x = (dc.getWidth() - statusWidth - nextWidth) / 2;

        dc.setColor(captionStatusColor, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x, CAPTION_CENTER_Y, mediumFont, captionStatus,
            Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
        dc.setColor(COLOR_SECONDARY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(x + statusWidth, CAPTION_CENTER_Y, mediumFont, next,
            Graphics.TEXT_JUSTIFY_LEFT | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    // Formats a duration as "<1m", "12m", or "3h".
    private function formatDuration(secs) as Lang.String {
        if (secs < 60) {
            return "<1m";
        }
        var mins = secs / 60;
        if (mins < 60) {
            return mins.toString() + "m";
        }
        return (mins / 60).toString() + "h";
    }

    ////////////////////////////////////////////////////////////////////////////
    // Graph
    ////////////////////////////////////////////////////////////////////////////

    private function drawGraph(dc as Graphics.Dc, bgs as Lang.Array?, nowSecs as Lang.Number, stale as Lang.Boolean) as Void {
        var highY = graphY(BG_HIGH);
        var midY = graphY(BG_MID);
        var lowY = graphY(BG_LOW);

        // Target range
        dc.setColor(COLOR_TARGET_BAND, Graphics.COLOR_TRANSPARENT);
        dc.fillRectangle(GRAPH_X, highY, GRAPH_W, lowY - highY);

        // High and low lines
        dc.setColor(COLOR_BG_HIGH, Graphics.COLOR_TRANSPARENT);
        dc.fillRectangle(GRAPH_X, highY, GRAPH_W, 1);
        dc.setColor(COLOR_BG_LOW, Graphics.COLOR_TRANSPARENT);
        dc.fillRectangle(GRAPH_X, lowY, GRAPH_W, 1);

        // Dashed middle line
        dc.setColor(COLOR_SECONDARY, Graphics.COLOR_TRANSPARENT);
        for (var x = GRAPH_X; x < GRAPH_X + GRAPH_W; x += 4) {
            dc.fillRectangle(x, midY, 2, 1);
        }

        // Readings
        if (bgs == null) {
            return;
        }
        for (var i = 0; i < bgs.size(); i += 1) {
            var reading = bgs[i];
            if (reading == null) {
                continue;
            }

            var ageSecs = nowSecs - reading["ts"] / 1000;
            if (ageSecs > 3600) {
                continue;
            }
            if (ageSecs < 0) {
                // Clocks of the watch and the Dexcom device may disagree a bit.
                ageSecs = 0;
            }

            var bg = reading["bg"];
            var x = GRAPH_X + ((3600 - ageSecs) * GRAPH_W) / 3600;
            var y = graphY(bg);

            if (stale) {
                dc.setColor(COLOR_SECONDARY, Graphics.COLOR_TRANSPARENT);
            } else {
                dc.setColor(colorForBg(bg), Graphics.COLOR_TRANSPARENT);
            }
            dc.fillRectangle(x - 2, y - 2, 5, 5);
        }
    }

    // Y coordinate of a glucose level in the graph.
    private function graphY(bg as Lang.Number) as Lang.Number {
        if (bg < GRAPH_MIN_BG) {
            bg = GRAPH_MIN_BG;
        } else if (bg > GRAPH_MAX_BG) {
            bg = GRAPH_MAX_BG;
        }
        return GRAPH_Y + GRAPH_H - ((bg - GRAPH_MIN_BG) * GRAPH_H) / (GRAPH_MAX_BG - GRAPH_MIN_BG);
    }

    ////////////////////////////////////////////////////////////////////////////
    // Time and date
    ////////////////////////////////////////////////////////////////////////////

    private function drawTimeAndDate(dc as Graphics.Dc) as Void {
        var centerX = dc.getWidth() / 2;

        var clock = System.getClockTime();
        var hour = clock.hour;
        var timeText;
        if (System.getDeviceSettings().is24Hour) {
            timeText = hour.format("%02d") + ":" + clock.min.format("%02d");
        } else {
            hour = hour % 12;
            if (hour == 0) {
                hour = 12;
            }
            timeText = hour.toString() + ":" + clock.min.format("%02d");
        }

        // Largest size whose digits don't overlap the graph, and fit in the
        // screen's width at the bottom of the digits.
        var timeFont = timeFonts[timeFonts.size() - 1];
        var maxTimeWidth = screenWidthAt(dc, TIME_BASELINE_Y) - 2 * EDGE_MARGIN;
        for (var i = 0; i < timeFonts.size(); i += 1) {
            var candidate = timeFonts[i];
            var digitTopY = TIME_BASELINE_Y - digitHeight(candidate);
            if (digitTopY >= GRAPH_Y + GRAPH_H + TIME_GAP
                    && dc.getTextWidthInPixels(timeText, candidate) <= maxTimeWidth) {
                timeFont = candidate;
                break;
            }
        }

        dc.setColor(COLOR_PRIMARY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(centerX, TIME_BASELINE_Y - Graphics.getFontAscent(timeFont), timeFont, timeText,
            Graphics.TEXT_JUSTIFY_CENTER);

        // Day of week and day of month, e.g. "SAT 5".
        var now = Gregorian.info(Time.now(), Time.FORMAT_SHORT);
        var dayOfWeek = (WatchUi.loadResource(m_weekResourceArray[(now.day_of_week as Lang.Number) - 1]) as Lang.String).toUpper();
        var dateText = dayOfWeek + " " + now.day.toString();

        dc.setColor(COLOR_SECONDARY, Graphics.COLOR_TRANSPARENT);
        dc.drawText(centerX, DATE_CENTER_Y, smallFont, dateText,
            Graphics.TEXT_JUSTIFY_CENTER | Graphics.TEXT_JUSTIFY_VCENTER);
    }

    ////////////////////////////////////////////////////////////////////////////
    // Helpers
    ////////////////////////////////////////////////////////////////////////////

    private function colorForBg(bg as Lang.Number) as Lang.Number {
        if (bg < BG_LOW) {
            return COLOR_BG_LOW;
        } else if (bg > BG_HIGH) {
            return COLOR_BG_HIGH;
        }
        return COLOR_PRIMARY;
    }

    // Draws text with its left end at `x` and its baseline at `baselineY`, so
    // that texts in different sizes line up at the bottom.
    private function drawTextOnBaseline(dc as Graphics.Dc, x as Lang.Numeric, baselineY as Lang.Number, font as Graphics.FontType, text as Lang.String) as Void {
        dc.drawText(x, baselineY - Graphics.getFontAscent(font), font, text, Graphics.TEXT_JUSTIFY_LEFT);
    }
}
