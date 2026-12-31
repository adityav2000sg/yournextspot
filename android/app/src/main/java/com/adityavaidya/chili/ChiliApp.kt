package com.adityavaidya.chili

import android.app.Application
import coil3.ImageLoader
import coil3.PlatformContext
import coil3.SingletonImageLoader
import coil3.disk.DiskCache
import coil3.disk.directory
import coil3.network.okhttp.OkHttpNetworkFetcherFactory
import com.adityavaidya.chili.data.Store

class ChiliApp : Application(), SingletonImageLoader.Factory {
    override fun onCreate() {
        super.onCreate()
        instance = this
        com.adityavaidya.chili.kit.L10n.load(this)
        com.adityavaidya.chili.app.place.SpotsSetup.start()
        // 1.3.6: the iPhone's store and session, in the order the iPhone starts them.
        com.adityavaidya.chili.core.PersonColour.load(this)
        com.adityavaidya.chili.app.friends.FriendsSetup.start()
        com.adityavaidya.chili.app.profile.MineSetup.start()
        com.adityavaidya.chili.core.Store.start()
        com.adityavaidya.chili.core.Session.start()
        store = Store(this)
    }

    // Venue photos are paid for once, so they're kept on disk (up to 250 MB) under the place's key.
    override fun newImageLoader(context: PlatformContext): ImageLoader =
        ImageLoader.Builder(context)
            .components { add(OkHttpNetworkFetcherFactory(callFactory = { store.api.http })) }
            .diskCache { DiskCache.Builder().directory(context.cacheDir.resolve("photos")).maxSizeBytes(250L * 1024 * 1024).build() }
            .build()

    companion object {
        lateinit var store: Store
            private set
        lateinit var instance: ChiliApp
            private set
    }
}
