package com.aurora.agent.sim

import com.aurora.agent.product.CodeReader
import com.google.zxing.BarcodeFormat
import com.google.zxing.BinaryBitmap
import com.google.zxing.DecodeHintType
import com.google.zxing.LuminanceSource
import com.google.zxing.MultiFormatReader
import com.google.zxing.NotFoundException
import com.google.zxing.RGBLuminanceSource
import com.google.zxing.common.GlobalHistogramBinarizer
import com.google.zxing.common.HybridBinarizer
import java.awt.image.BufferedImage
import java.io.ByteArrayInputStream
import javax.imageio.ImageIO

/** Reads product barcodes on this computer with ZXing. On Android the same library gets the camera's own picture. */
class Barcodes : CodeReader {
    private val hints = mapOf(DecodeHintType.TRY_HARDER to true, DecodeHintType.POSSIBLE_FORMATS to listOf(BarcodeFormat.EAN_13, BarcodeFormat.UPC_A, BarcodeFormat.EAN_8))
    override fun read(jpeg: ByteArray): String? {
        val i: BufferedImage = ImageIO.read(ByteArrayInputStream(jpeg)) ?: return null
        // TRY_HARDER looks at one sideways turn too; the binarisers differ in blur and uneven light.
        return attempt(pixels(i))
    }
    private fun pixels(i: BufferedImage): LuminanceSource = RGBLuminanceSource(i.width, i.height, i.getRGB(0, 0, i.width, i.height, null, 0, i.width))
    private fun attempt(s: LuminanceSource): String? {
        for (b in listOf(HybridBinarizer(s), GlobalHistogramBinarizer(s))) try { return MultiFormatReader().decode(BinaryBitmap(b), hints).text } catch (_: NotFoundException) { /* try the other way */ }
        return null
    }
}
