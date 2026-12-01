# InPost Legacy

<p align="center">
  <img src="release.png" width="300" alt="InPost Legacy running on an iPhone 4S">
</p>

An unofficial InPost Mobile client for jailbroken iOS 6, ported from the Android app
(`pl.inpost.inmobile` 4.24.0).

Not tested on other versions but support is coming at least from iOS 5 - 10

This app was made with the help of AI.

## Features

- log in by scanning a QR code from the [InPost3DS helper page](https://tehfridge.github.io/inpost-helper/)
  (the InPost login page doesn't work in iOS 6)
- track parcels, add one by its shipment number
- pickup code and QR code, works offline
- open the locker remotely
- parcels you're sending and returns, with drop-off codes
- find lockers nearby, as a list or on a map
- Polish and English

Sending new parcels (BLIK payment, InCoins coupon) is in testing and hidden for now.
Avaliable with a hidden menu
Only the Polish InPost market is supported.


━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━

# PL

Nieoficjalny klient InPost Mobile dla iOS 6 z jailbreakiem, przeportowany z aplikacji na Androida.

- logowanie przez zeskanowanie kodu QR ze [strony pomocniczej InPost3DS](https://tehfridge.github.io/inpost-helper/)
- śledzenie paczek, dodawanie paczki po numerze
- kod odbioru i kod QR, działa offline
- zdalne otwieranie skrytki
- wysyłane paczki i zwroty z kodami nadania
- paczkomaty w pobliżu, lista lub mapa
- polski i angielski

Nadawanie nowych paczek jest w testach i na razie ukryte.

Podziękowania dla [TehFridge](https://github.com/TehFridge) za
[InPost3DS](https://github.com/TehFridge/InPost3DS).

Aplikacja nie jest powiązana z InPost sp. z o.o. Korzystasz na własne ryzyko.


## Requirements

- jailbroken iOS 6 device
- updated root certificates (tlsroot.litten.ca)
- TLSFix tweak

## Install

Install the `.deb` with `dpkg -i`, or the `.ipa` with AppSync.

## Build

```
./build.sh
```

Writes `build/InPostLegacy.app`, a `.deb` and an `.ipa`.

## Thanks

Big thanks to the original InPost porter (???) [TehFridge](https://github.com/TehFridge) for
[InPost3DS](https://github.com/TehFridge/InPost3DS) and its login helper. 

Also uses [qrcodegen](https://www.nayuki.io/page/qr-code-generator-library) by Nayuki (MIT)
and [quirc](https://github.com/dlbeer/quirc) (ISC).

## Disclaimer

Not affiliated with InPost sp. z o.o. It uses the InPost Mobile API with your owns account.
Use at your own risk.
