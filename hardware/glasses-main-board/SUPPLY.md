# Which parts depend on China, and what replaces them

Checked 2026-12-25, for the glasses board (this folder). Nothing here has been ordered or tested.

**Result:** three parts and the board maker are Chinese, and the batteries are not chosen yet. Each has a replacement that still fits the slim arm, but the display and the camera need new work.

"Chinese" here means the **company** is Chinese. Non-Chinese companies also make parts in China, so the country of manufacture has to be asked for part by part before volume buying.

## To replace

| Part | Now | Replacement | What changes |
| --- | --- | --- | --- |
| LTE modem | Quectel EG800Q (China) | **Trasna LEXI-R10401D** (bought from u-blox in 2025), 16 × 16 × 2.0 mm, [made in Malaysia](https://futureelectronics.com/p/semiconductors--wireless-rf--rf-modules-solutions--cellular--4g-lte/lexi-r10401d-00b-trasna-3182735) | Smaller, same speed. [Approved](https://cdn.prod.website-files.com/66db0a16ec359c496fe320da/68a87a308c0cba33ac98284c_Lexi-R10%20product%20summary.pdf) for AT&T, Verizon and FirstNet, the US network for police and rescue. Future sells it from 500 pieces ($20.37 each), none in stock, 22 weeks |
| Modem, second source | | [Telit Cinterion LE310Q1](https://www.telit.com/wp-content/uploads/2025/06/TC_LE310Q1_Product_Brief.pdf), 18 × 15 × 2.6 mm | Sold singly: [$23.70](https://techship.com/product/telit-cinterion-le310q1-ww-lte-cat-1bis-lga/?variant=001), but that shop has none until May 2027. T-Mobile approval still planned |
| Display projector | JBD Hummingbird Mini II (China), green, 640 × 480, 0.15 cm³, 0.3 g, 60 mW | **[Himax front-lit LCoS](https://www.himax.com.tw/wp-content/uploads/2026/01/PR-Himax-and-Vuzix-to-Introduce-a-Lightweight-Prescription-Ready-Optical-Reference-Design-for-AR-Glasses-at-CES-2026-Final.pdf) (Taiwan) with a Vuzix lens (USA)**, 720 × 720, 0.34 cm³, 0.79 g, [200 mW](https://www.himax.com.tw/wp-content/uploads/2026/04/PR-Himax-at-SID-2026-Final.pdf) | Gains full colour, more pixels and a matching lens. Uses about 0.14 W more, about an hour of display-on time. The estimate is now about 3.5 h with it (`power.py`). Connection type and price are not public |
| Camera | OV5640 class. OmniVision belongs to a [Shanghai group](https://en.wikipedia.org/wiki/OmniVision_Group) | A Sony or onsemi MIPI sensor in a small module, for example [Leopard Imaging](https://www.vision-systems.com/embedded/product/55352796/leopard-imaging-inc-leopard-imagings-compact-12mp-camera-modules-for-embedded-vision) (USA) with a Sony IMX681, 12 megapixels, autofocus. Size and price not published | See below |
| Batteries | sizes only (501640, 501045), no maker | [Routejade](https://www.routejade.com/en/html/company/) (Korea, now with Enovix, USA) makes pouch cells in Nonsan | They have to say if they make these sizes, the price and the minimum order |
| Board maker | JLCPCB (China) | [Eurocircuits](https://www.eurocircuits.com/) (Hungary, Germany) or [Sierra Circuits](https://www.protoexpress.com/products/hdi-printed-circuit-boards/) (USA) | JLCPCB is fine for prototypes. The redraw should use hole sizes the others make too: ours are 0.1 mm, and Sierra lists 0.13 mm drilled |

A second display choice is [Avegant](https://avegant.com/light-engines-for-ar-glasses/) (USA): 0.7 cm³, 1.4 g, 150 mW, sold as evaluation kits.

## The camera needs a decision in the chip

Our chip takes an 8-bit parallel camera. The non-Chinese sensor we found with that plug and its own picture processing, onsemi MT9M114, is [obsolete](https://www.digikey.com/en/products/detail/onsemi/MT9M114EBLSTCZ-CR/5321744) and only 1.3 megapixels. So:

1. The main board carries only MIPI camera wires, which is what the Qualcomm card needs anyway.
2. Our card gets a [Toshiba TC358746](https://www.eenewseurope.com/sites/default/files/documents/toshiba/Toshiba_TC358746.pdf) (Japan, 4.5 × 4.5 × 1.0 mm), which turns MIPI into parallel. There is room: `check_card.py` shows no overlaps.
3. These sensors give raw pixels, so our chip must also turn them into a colour picture (colour, white balance, exposure). That is a new block. The Snapdragon has one.
4. Until then an OV5640 works on the same wires for bench tests.

## Parts from companies outside China

| Part | Company | Country |
| --- | --- | --- |
| Working memory S80KS5122 | Infineon | Germany |
| Storage EMMC08G-CT32 | Kingston | USA. The [datasheet](https://www.mouser.com/catalog/specsheets/Kingston_10-22-2025_EMMC08G-CT32-02EB0%20-%20v1.0.pdf) says "TAIWAN or CHINA" on the chip, so ask for Taiwan |
| Charger and power nPM1300 | Nordic Semiconductor | Norway |
| Supplies and reset | Texas Instruments | USA |
| Gyro LSM6DSV16X | STMicroelectronics | Switzerland |
| Speaker amplifier MAX98357A | Analog Devices | USA |
| Clock SiT8008 | SiTime | USA |
| Plugs | Hirose, Amphenol | Japan, USA |
| Buttons | Panasonic | Japan |
| Qualcomm card | Beacon EmbeddedWorks, Qualcomm chip | USA |

Not chosen yet, so pick non-Chinese makers: eSIM, speaker, microphones, antenna, small resistors, capacitors and coils.

## Rules that matter

- Quectel is on the Pentagon's list of Chinese military companies. The Defense Department can't buy its modules directly since 30 June 2026, and contractors' products follow on 30 June 2027 ([WireScreen](https://wirescreen.ai/briefings/the-module-wars)).
- These lists change. A lawyer should confirm the rules for each customer and country before a sale.

## Still to ask, in writing

1. Trasna and Telit: who designed the modem chip inside? Trasna doesn't publish it. Telit's is sold as Qualcomm QCX216.
2. Every maker: the country of manufacture for the exact part number.
3. Himax and Vuzix: connection type, price, samples and the lens drawing.
4. Raw materials can't be made fully free of China. Speaker magnets, for example, usually use rare earths, most of which are refined there.

The desk demo board also uses Chinese parts (Espressif ESP32-S3, WCH CH334F, OV2640). It is a bench tool, not the product.
