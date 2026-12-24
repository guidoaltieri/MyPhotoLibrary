package io.github.guidoaltieri.myphotolibrary.data

import io.github.guidoaltieri.myphotolibrary.core.Group
import io.github.guidoaltieri.myphotolibrary.core.Item
import io.github.guidoaltieri.myphotolibrary.core.Library
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch

/**
 * La libreria in ordine di data, tenuta in memoria: rileggere decine di migliaia di foto a ogni cambio di vista
 * lascerebbe lo schermo vuoto per secondi. All'avvio compaiono subito le più recenti, poi tutte; quando la
 * fototeca cambia si rilegge in sottofondo e intanto resta quella di prima.
 */
class Timeline(private val lib: Library, version: StateFlow<Int>, scope: CoroutineScope, onError: (Exception) -> Unit) {
    /** [complete]: ci sono tutte le foto, non solo le più recenti. */
    class Shown(val items: List<Item>, val complete: Boolean, private val groups: Map<String, List<Group>>) {
        fun groups(level: String) = groups.getValue(level)
    }

    val shown = MutableStateFlow<Shown?>(null)

    init {
        scope.launch(Dispatchers.IO) { version.refresh {
            try {
                if (shown.value == null) lib.latest(FIRST).let { if (it.size == FIRST) shown.value = prepare(it, false) }
                shown.value = prepare(lib.all(), true)
            } catch (e: Exception) {
                onError(e)
            }
        } }
    }

    private fun prepare(items: List<Item>, complete: Boolean) = Shown(items, complete, mapOf(
        "years" to Library.group(items, "year", 6), "months" to Library.group(items, "month", 6), "days" to Library.group(items, "day", 9)))

    private companion object { const val FIRST = 600 }
}

/**
 * Esegue [read] ora e a ogni modifica. Una lettura cominciata arriva sempre in fondo, e dopo una lunga si riposa
 * altrettanto: durante una scansione le modifiche sono continue e ricominciare ogni volta non mostrerebbe mai niente.
 */
suspend fun Flow<Int>.refresh(read: suspend () -> Unit) = collect {
    val t = System.currentTimeMillis()
    read()
    delay((System.currentTimeMillis() - t).coerceIn(0, 3000))
}
