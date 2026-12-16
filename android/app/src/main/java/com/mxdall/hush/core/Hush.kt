package com.mxdall.hush.core

import android.app.Application

/** Process-wide holder for the one Session. */
object Hush {
    lateinit var app: Application
        private set
    lateinit var session: Session
        private set

    fun attach(application: Application) {
        app = application
        session = Session(application)
    }
}
