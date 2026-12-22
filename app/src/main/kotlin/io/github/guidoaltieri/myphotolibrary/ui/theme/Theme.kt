package io.github.guidoaltieri.myphotolibrary.ui.theme

import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.ColorScheme
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Shapes
import androidx.compose.material3.Typography
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.text.ExperimentalTextApi
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontVariation
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import androidx.core.view.WindowCompat
import io.github.guidoaltieri.myphotolibrary.R

/*
 * Tre temi con la stessa struttura: uno sfondo appena tinto, schede un gradino più chiare e un solo
 * colore d'accento (l'indaco del fiore dell'icona). Il resto del colore lo mettono le foto e i
 * simboli delle raccolte.
 */
private val Light = lightColorScheme(
    primary = Color(0xFF4453D6), onPrimary = Color.White, primaryContainer = Color(0xFFE1E4FF), onPrimaryContainer = Color(0xFF1B2585),
    inversePrimary = Color(0xFFB4BCFF),
    secondary = Color(0xFF575D7E), onSecondary = Color.White, secondaryContainer = Color(0xFFE1E4FF), onSecondaryContainer = Color(0xFF1B2585),
    tertiary = Color(0xFFD6336C), onTertiary = Color.White, tertiaryContainer = Color(0xFFFFE0EA), onTertiaryContainer = Color(0xFF7A0F38),
    background = Color(0xFFF4F5FB), onBackground = Color(0xFF181A26), surface = Color(0xFFF4F5FB), onSurface = Color(0xFF181A26),
    surfaceVariant = Color(0xFFE6E8F2), onSurfaceVariant = Color(0xFF5B5F74), surfaceTint = Color(0xFF4453D6),
    surfaceBright = Color.White, surfaceDim = Color(0xFFDDDFEA), surfaceContainerLowest = Color.White, surfaceContainerLow = Color.White,
    surfaceContainer = Color.White, surfaceContainerHigh = Color.White, surfaceContainerHighest = Color(0xFFE6E8F2),
    outline = Color(0xFF8C90A6), outlineVariant = Color(0xFFDFE1ED), error = Color(0xFFC62839), onError = Color.White,
    errorContainer = Color(0xFFFFE1E3), onErrorContainer = Color(0xFF7A0C1A))

private val Dark = darkColorScheme(
    primary = Color(0xFFB0B9FF), onPrimary = Color(0xFF17206F), primaryContainer = Color(0xFF343F9C), onPrimaryContainer = Color(0xFFE1E4FF),
    inversePrimary = Color(0xFF4453D6),
    secondary = Color(0xFFC1C5E3), onSecondary = Color(0xFF2A2F4B), secondaryContainer = Color(0xFF343F9C), onSecondaryContainer = Color(0xFFE1E4FF),
    tertiary = Color(0xFFFF9DBB), onTertiary = Color(0xFF5F0A2B), tertiaryContainer = Color(0xFF7A2145), onTertiaryContainer = Color(0xFFFFE0EA),
    background = Color(0xFF14151D), onBackground = Color(0xFFE9EAF3), surface = Color(0xFF14151D), onSurface = Color(0xFFE9EAF3),
    surfaceVariant = Color(0xFF2B2D3A), onSurfaceVariant = Color(0xFFA9ADC2), surfaceTint = Color(0xFFB0B9FF),
    surfaceBright = Color(0xFF383A49), surfaceDim = Color(0xFF14151D), surfaceContainerLowest = Color(0xFF0F1017), surfaceContainerLow = Color(0xFF1E202B),
    surfaceContainer = Color(0xFF222430), surfaceContainerHigh = Color(0xFF282A37), surfaceContainerHighest = Color(0xFF333645),
    outline = Color(0xFF7C8097), outlineVariant = Color(0xFF323545), error = Color(0xFFFFB0B4), onError = Color(0xFF680A18),
    errorContainer = Color(0xFF8C1D2B), onErrorContainer = Color(0xFFFFE1E3))

/** Neri puri: su uno schermo OLED lo sfondo è spento, restano solo le foto. */
private val Black = Dark.copy(
    background = Color.Black, surface = Color.Black, surfaceDim = Color.Black, surfaceContainerLowest = Color.Black,
    surfaceVariant = Color(0xFF1D1E27), surfaceContainerLow = Color(0xFF101117), surfaceContainer = Color(0xFF14151C),
    surfaceContainerHigh = Color(0xFF191A23), surfaceContainerHighest = Color(0xFF262833), outlineVariant = Color(0xFF242631))

@OptIn(ExperimentalTextApi::class)
private val Figtree = FontFamily(listOf(400, 500, 600, 700, 800).map { w ->
    Font(R.font.figtree, FontWeight(w), variationSettings = FontVariation.Settings(FontVariation.weight(w)))
})

private val Type = Typography().run {
    fun TextStyle.f(weight: FontWeight? = null, tight: Boolean = false) =
        copy(fontFamily = Figtree, fontWeight = weight ?: fontWeight, letterSpacing = if (tight) (-0.02).em else 0.em)
    Typography(displayLarge.f(FontWeight.ExtraBold, true), displayMedium.f(FontWeight.ExtraBold, true), displaySmall.f(FontWeight.ExtraBold, true),
        headlineLarge.f(FontWeight.ExtraBold, true), headlineMedium.f(FontWeight.Bold, true), headlineSmall.f(FontWeight.Bold, true),
        titleLarge.f(FontWeight.Bold, true), titleMedium.f(FontWeight.SemiBold), titleSmall.f(FontWeight.SemiBold),
        bodyLarge.f(), bodyMedium.f(), bodySmall.f(), labelLarge.f(FontWeight.SemiBold), labelMedium.f(FontWeight.SemiBold), labelSmall.f(FontWeight.SemiBold))
}

private val Shapes = Shapes(RoundedCornerShape(10.dp), RoundedCornerShape(14.dp), RoundedCornerShape(18.dp), RoundedCornerShape(24.dp), RoundedCornerShape(32.dp))

@Composable
fun isDark(theme: String): Boolean = when (theme) {
    "light" -> false
    "dark", "black" -> true
    else -> isSystemInDarkTheme()
}

fun schemeOf(theme: String, dark: Boolean): ColorScheme = if (theme == "black") Black else if (dark) Dark else Light

/** Chiaro, scuro, nero puro, o come il sistema. */
@Composable
fun AppTheme(theme: String, content: @Composable () -> Unit) {
    val dark = isDark(theme)
    BarIcons(light = !dark)
    MaterialTheme(colorScheme = schemeOf(theme, dark), typography = Type, shapes = Shapes) {
        CompositionLocalProvider(LocalContentColor provides MaterialTheme.colorScheme.onSurface, content = content)
    }
}

/** Contenuti sopra una foto (visore, presentazione): sempre chiari su nero, qualunque sia il tema. */
@Composable
fun OnBlack(content: @Composable () -> Unit) {
    val before = MaterialTheme.colorScheme.background != Color.Black && MaterialTheme.colorScheme.onSurface == Light.onSurface
    BarIcons(light = false, restore = before)
    MaterialTheme(colorScheme = Black, typography = Type, shapes = Shapes) {
        CompositionLocalProvider(LocalContentColor provides Color.White, content = content)
    }
}

private tailrec fun Context.activity(): Activity? = this as? Activity ?: (this as? ContextWrapper)?.baseContext?.activity()

/** Icone della barra di stato leggibili sullo sfondo dell'app, che può non seguire il tema del sistema. */
@Composable
private fun BarIcons(light: Boolean, restore: Boolean? = null) {
    val view = LocalView.current
    DisposableEffect(light, view) {
        val c = view.context.activity()?.window?.let { WindowCompat.getInsetsController(it, view) }
        fun set(on: Boolean) { c?.isAppearanceLightStatusBars = on; c?.isAppearanceLightNavigationBars = on }
        set(light)
        onDispose { restore?.let(::set) }
    }
}
