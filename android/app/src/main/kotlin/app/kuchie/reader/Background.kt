package app.kuchie.reader

import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executor
import java.util.concurrent.Executors

private val main = Handler(Looper.getMainLooper())

// Two at a time: enough that a slow file does not hold up the rest, without crowding out the
// interface on a phone with few cores.
private val workers = Executors.newFixedThreadPool(2) { task ->
    Thread(task, "kuchie-work").apply { priority = Thread.NORM_PRIORITY - 1 }
}

internal fun onMain(block: () -> Unit) {
    main.post(block)
}

/** Answers with what [work] returns, off the main thread. */
internal fun MethodChannel.Result.answer(
    code: String,
    worker: Executor = workers,
    work: () -> Any?,
) = worker.execute {
    val outcome = try {
        Result.success(work())
    } catch (error: Throwable) {
        Log.w("Kuchie", code, error)
        Result.failure(error)
    }
    onMain {
        outcome.fold(::success) { error(code, it.message ?: it.javaClass.simpleName, null) }
    }
}
