<img align="right" width="200" src="photo.png">

# Dextrack — a Garmin watch face with blood glucose monitoring

Dextrack is a Garmin watch face that shows last hour of blood glucose readings,
obtained from Dexcom share API.

**Please make sure to check the official Dexcom app before making bolus or
eating decisions!**

**Currently only Garmin Fenix 7s Pro is supported.**

## User interface

<img align="right" src="screenshot_annotated.png">

1. Last blood glucose reading obtained from Dexcom share.

   Shown in red below 80 mg/dl, and in blue above 200 mg/dl.

   The reading is not shown when the last request to Dexcom share failed, or
   when the reading is 10 minutes old or older. In its place, a message in
   orange says why:

   - The error from the last request, e.g. "BLE unavailable" when the phone
     is not connected, or what the watch face is doing during the login
     sequence.
   - "REQ. RECENT DATA" when the last reading is 10 minutes old or older.
   - "No data" when Dexcom share has no readings.

2. Blood glucose change rate, based on the last two readings.

   "-0.2/m" in the screenshot means that between the last two readings, the bg
   level was dropping 0.2 mg/dl per minute. Shown in the same color as (1).

3. When the last reading was done, as reported by Dexcom, and when the next
   request to Dexcom share will be done.

   "2m ago" in the screenshot means the shown bg level (132 mg/dl) was read by
   Dexcom 2 minutes ago. When this number is less than 5, you don't need to
   check your phone or Dexcom device for a more recent reading, as Dexcom reads
   every 5 minutes. When it's larger than 5, it's possible that your phone or
   Dexcom device will show a more recent reading. It's shown in orange when the
   last reading is 10 minutes old or older.

   "next in 3m" is when the next request to Dexcom share will be done, to read
   more recent numbers. In the last minute it counts down in seconds.

   An important limitation to be aware of is Garmin SDK requires at least 5
   minutes between HTTP requests. This means once we get the recent numbers
   from Dexcom share, we have to wait at least 5 minutes before requesting bg
   levels again.

   In most cases, the number you will see here will be 5 or less. However in
   some cases, to catch up with recent readings without too much delay,
   Dextrack waits more than 5 minutes before reading bg levels.

   For example, suppose we requested bg levels at 14:08, and the most recent
   reading was done at 14:05. We will show 3-minute-old bg level in (1). If we
   keep reading new bg levels every 5 minutes, we will always show 3-minute-old
   data.

   So in this case we wait 7 minutes instead 5. This means we will miss the
   reading at 14:10, but starting from 14:15 we will always show the most
   recent reading, with only a few seconds delay.

4. Last hour of glucose levels, plotted in a graph, the latest on the right.

   - Green band: target range, 80 to 200 mg/dl
   - Blue line: 200 mg/dl
   - Red line: 80 mg/dl
   - Dashed gray line: in the middle, 140 mg/dl

   Readings below 80 mg/dl are shown in red, and above 200 mg/dl in blue.

5. Current time and date. The time follows the watch's 12/24-hour setting.

6. Current weather, as synced from the phone, in the watch's temperature
   units.

7. Watch battery level. Shown in red at 20% and below.

## Installation

Dextrack is currently not available on Connect IQ Store, as it currently has no
way of configuring Dexcom username, password, and share server to use (based on
location). See development section below for details.

This will be fixed soon, and you will be able to install and configure it like
any other watch face in Connect IQ Store.

To install Dextrack on your watch, you first need to get your account id. This
is easily done by running this command after cloning the git repo: (requires
Python 3)

```
$ ./tools/get_account_id.py <your Dexcom login> <your Dexcom password>
```

`<your Dexcom login>` is what you use to sign in to Dexcom: your username,
email, or phone number. Phone numbers need to be in international format with a
leading `+` and the country code, e.g. `+447123456789`.

This tool will print a line with 36 characters. This is your Dexcom account id.
You can check that the account id and password work by printing your latest
readings:

```
$ ./tools/get_bg_levels.py <your Dexcom account id> <your Dexcom password>
```

Copy the account id, and create the file `source/Secrets.mc` with contents:

```
(:background)
const DEX_ACCOUNT_ID = "<your Dexcom account id>";

(:background)
const DEX_PASSWORD = "<your Dexcom password>";
```

Now you can compile the project as usual (see [Garmin's tutorial][1]), **using
SDK version 9.3.0** with up-to-date device files from the SDK Manager, and copy
the generated file (the one with extension `.prg`) to your watch (e.g. to
`Primary/GARMIN/APPS`).

**If you are in the US**, update "shareous1" to "share2" in
`tools/get_account_id.py`, `tools/get_bg_levels.py`, and
`source/BgServices.mc`.

[1]: https://developer.garmin.com/connect-iq/connect-iq-basics/getting-started/

## Development

I spent hours but failed to add a settings page to allow configuring Dexcom
username, password, and share server. Any help on this would be appreciated.

Once we have a settings page I will publish Dextrack on Connect IQ Store.

## Thanks

Dextrack would not be possible without xDrip developers' heroic effort to [hack
a Dexcom app and reverse engineer the Dexcom share API][2].

[2]: https://github.com/StephenBlackWasAlreadyTaken/xDrip/issues/182#issuecomment-1164859237

## Related software

- [xDrip][3]
- [Dex CGM app][4] (not open source) is what I used on my watch before writing
  Dextrack.

[3]: https://github.com/NightscoutFoundation/xDrip
[4]: https://apps.garmin.com/en-US/apps/0bf06c99-78f1-4b93-83d3-03f2317720b9
