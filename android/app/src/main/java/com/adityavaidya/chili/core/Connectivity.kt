package com.adityavaidya.chili.core

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.adityavaidya.chili.ChiliApp
import kotlinx.coroutines.launch

/** Whether there's a connection, and sending what waited once there is again (Connectivity in API.swift). */
object Connectivity {
    var online by mutableStateOf(true); private set
    private val back = mutableListOf<suspend () -> Unit>()
    /** Something else to send when the connection is back (Chats.flush). */
    fun onBack(f: suspend () -> Unit) { back += f }

    fun start() {
        val m = ChiliApp.instance.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager ?: return
        online = m.activeNetwork != null
        runCatching {
            m.registerDefaultNetworkCallback(object : ConnectivityManager.NetworkCallback() {
                override fun onAvailable(network: Network) = say(true)
                override fun onLost(network: Network) = say(false)
            })
        }
    }
    private fun say(on: Boolean) {
        Session.scope.launch {
            val was = online; online = on
            if (was || !on) return@launch
            SignOutQueue.flush(); Store.flush()
            for (f in back) f()
            Session.refreshIfHalf()
        }
    }
}
