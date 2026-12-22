package io.github.guidoaltieri.myphotolibrary.data

import android.content.Context
import android.content.Intent
import android.net.Uri
import io.github.guidoaltieri.myphotolibrary.core.Clouds
import io.github.guidoaltieri.myphotolibrary.core.Rclone
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking

/** Un accesso in corso. Vive fuori dalle schermate: durante l'accesso l'utente passa al browser. */
class CloudLogin(private val ctx: Context, private val clouds: CloudManager, private val scope: CoroutineScope) {
    sealed interface State {
        data object Idle : State
        data object Working : State
        /** In attesa del browser, aperto su [link]. */
        data class Browser(val link: String) : State
        data class Asking(val question: Rclone.Question) : State
        data class Failed(val message: String) : State
        data class Done(val account: CloudManager.Account) : State
    }

    val state = MutableStateFlow<State>(State.Idle)
    private var job: Job? = null
    @Volatile private var answer: CompletableDeferred<String?>? = null
    @Volatile private var attempt = 0

    fun start(p: Clouds.Provider, values: Map<String, String>) {
        if (job?.isActive == true) return
        val mine = ++attempt
        fun set(s: State) { if (attempt == mine) state.value = s }
        state.value = State.Working
        if (p.login == Clouds.Login.BROWSER) CloudLoginService.start(ctx, p.name)
        job = scope.launch {
            try {
                val a = clouds.connect(p, values, openLink = { link -> set(State.Browser(link)); openBrowser(link) }) { q ->
                    if (attempt != mine) return@connect null
                    val d = CompletableDeferred<String?>()
                    answer = d
                    set(State.Asking(q))
                    runBlocking { d.await() }.also { set(State.Working) }
                }
                // annullato proprio mentre finiva: l'account non resta collegato di nascosto
                if (attempt == mine) set(State.Done(a)) else clouds.disconnect(a.remote)
            } catch (e: Exception) {
                set(State.Failed(Clouds.explain(e.message ?: e.javaClass.simpleName)))
            } finally {
                CloudLoginService.stop(ctx)
            }
        }
    }

    fun openBrowser(link: String) {
        try {
            ctx.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(link)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        } catch (e: Exception) {
            state.value = State.Failed("Nessun browser per completare l'accesso.")
            clouds.rclone.cancelLogin()
        }
    }

    fun reply(text: String?) { answer?.complete(text); answer = null }

    /** Chiude la schermata: un accesso a metà si interrompe. */
    fun cancel() {
        attempt++
        state.value = State.Idle
        reply(null)
        if (job?.isActive == true) scope.launch { clouds.rclone.cancelLogin() }
    }
}
