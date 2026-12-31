package com.adityavaidya.chili.app.onboarding

import android.app.Activity
import androidx.compose.animation.AnimatedContent
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.text.LinkAnnotation
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextLinkStyles
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.withLink
import androidx.compose.ui.unit.dp
import androidx.credentials.CredentialManager
import androidx.credentials.CustomCredential
import androidx.credentials.GetCredentialRequest
import com.adityavaidya.chili.BuildConfig
import com.adityavaidya.chili.core.AppConfig
import com.adityavaidya.chili.core.Session
import com.adityavaidya.chili.kit.Corner
import com.adityavaidya.chili.kit.EmberButton
import com.adityavaidya.chili.kit.Ember
import com.adityavaidya.chili.kit.L
import com.adityavaidya.chili.kit.LocalDark
import com.adityavaidya.chili.kit.TextLink
import com.adityavaidya.chili.kit.Typo
import com.adityavaidya.chili.kit.corner
import com.adityavaidya.chili.kit.emberSurface
import com.adityavaidya.chili.kit.glass
import com.adityavaidya.chili.kit.rowPress
import com.adityavaidya.chili.kit.sf
import com.google.android.libraries.identity.googleid.GetSignInWithGoogleOption
import com.google.android.libraries.identity.googleid.GoogleIdTokenCredential
import kotlinx.coroutines.launch

private enum class Step { Start, Email, Code }

/**
 * The iPhone's SignInButtons (ProfileView.swift). Android has no Sign in with Apple of its own, so its solid white (dark)
 * or black (light) button is "Continue with email", with a six-digit code; Google sits under it once it's set up. The
 * code steps open in place. Same agreement line under them.
 */
@Composable
fun SignInButtons(returning: Boolean = false) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val dark = LocalDark.current
    var step by remember { mutableStateOf(Step.Start) }
    var email by remember { mutableStateOf("") }
    var code by remember { mutableStateOf("") }

    Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        if (Session.tooYoung) {
            Text(L("Accounts are for people aged 16 and over. What you log stays on this phone."), style = Typo.body, color = Ember.ink2)
        }
        AnimatedContent(step, label = "signin") { s ->
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                when (s) {
                    Step.Start -> {
                        val bg = if (dark) Color.White else Color.Black
                        val fg = if (dark) Color.Black else Color.White
                        Row(Modifier.fillMaxWidth().heightIn(min = 52.dp).clip(corner(Corner.small)).background(bg).rowPress { step = Step.Email },
                            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally)) {
                            Icon(sf("envelope.fill"), null, tint = fg, modifier = Modifier.size(19.dp))
                            Text(L("Continue with email"), color = fg, style = Typo.body.copy(fontWeight = FontWeight.Medium, fontSize = Typo.body.fontSize * 1.12f))
                        }
                        if (BuildConfig.GOOGLE_WEB_CLIENT_ID.isNotEmpty()) {
                            val shape = RoundedCornerShape(Corner.small.dp)
                            Row(Modifier.fillMaxWidth().heightIn(min = 52.dp).emberSurface(shape).border(1.dp, Ember.ink.copy(alpha = 0.15f), shape).clip(shape).rowPress {
                                scope.launch {
                                    runCatching {
                                        val option = GetSignInWithGoogleOption.Builder(BuildConfig.GOOGLE_WEB_CLIENT_ID).build()
                                        val req = GetCredentialRequest.Builder().addCredentialOption(option).build()
                                        val cred = CredentialManager.create(context).getCredential(context as Activity, req).credential
                                        if (cred is CustomCredential && cred.type == GoogleIdTokenCredential.TYPE_GOOGLE_ID_TOKEN_CREDENTIAL) {
                                            Session.signInWithGoogle(GoogleIdTokenCredential.createFrom(cred.data).idToken)
                                        }
                                    }.onFailure { if (it !is androidx.credentials.exceptions.GetCredentialCancellationException) Session.error = L("Google sign-in didn't finish. Try again.") }
                                }
                            }, verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally)) {
                                Text("G", color = Ember.ink, style = Typo.body.copy(fontWeight = FontWeight.Bold, fontSize = Typo.body.fontSize * 1.18f))
                                Text(L("Continue with Google"), color = Ember.ink, style = Typo.body.copy(fontWeight = FontWeight.Medium, fontSize = Typo.body.fontSize * 1.18f), maxLines = 1)
                            }
                        }
                    }
                    Step.Email -> {
                        Field(email, { email = it.trim() }, L("Your email"), KeyboardType.Email)
                        EmberButton(L("Send me a code"), enabled = !Session.busy && email.contains("@") && email.contains(".")) {
                            scope.launch { if (Session.startEmail(email)) step = Step.Code }
                        }
                        TextLink(L("Back"), Modifier.align(Alignment.CenterHorizontally), chevron = false) { step = Step.Start }
                    }
                    Step.Code -> {
                        Text(L("We sent a 6-digit code to %@. It lasts 10 minutes.", email), color = Ember.ink2, style = Typo.secondary)
                        Field(code, { code = it.filter(Char::isDigit).take(6) }, L("6-digit code"), KeyboardType.NumberPassword)
                        EmberButton(L("Sign in"), enabled = !Session.busy && code.length == 6) { scope.launch { Session.verifyEmail(email, code) } }
                        TextLink(L("Use a different email"), Modifier.align(Alignment.CenterHorizontally), chevron = false) { code = ""; step = Step.Email }
                    }
                }
            }
        }
        if (Session.busy && step == Step.Start) CircularProgressIndicator(Modifier.size(22.dp).align(Alignment.CenterHorizontally), color = Ember.ink2, strokeWidth = 2.dp)
        Session.error?.let { Text(it, color = Ember.ember, style = Typo.secondary) }
        Agreement()
    }
}

/** Said before anyone signs in, with the terms one tap away. */
@Composable
private fun Agreement() {
    val terms = AppConfig.apiBase + "/terms"
    val whole = L("By continuing, you say you're 16 or older and agree to the [Terms](%@).", terms)
    val open = whole.indexOf('['); val close = whole.indexOf("](")
    val text = buildAnnotatedString {
        if (open >= 0 && close > open) {
            append(whole.substring(0, open))
            withLink(LinkAnnotation.Url(terms, TextLinkStyles(SpanStyle(color = Ember.link, fontWeight = FontWeight.SemiBold)))) { append(whole.substring(open + 1, close)) }
            append(whole.substring(whole.indexOf(')', close) + 1))
        } else append(whole)
    }
    Text(text, style = Typo.caption, color = Ember.ink2, textAlign = TextAlign.Center, modifier = Modifier.fillMaxWidth())
}

/** A typed field with the iPhone's glass capsule look. */
@Composable
fun Field(value: String, onChange: (String) -> Unit, hint: String, type: KeyboardType = KeyboardType.Text) {
    Row(Modifier.fillMaxWidth().heightIn(min = 52.dp).glass(RoundedCornerShape(26.dp)).padding(horizontal = 16.dp), verticalAlignment = Alignment.CenterVertically) {
        BasicTextField(value, onChange, singleLine = true, textStyle = Typo.body.copy(color = Ember.ink), cursorBrush = SolidColor(Ember.ember),
            keyboardOptions = KeyboardOptions(keyboardType = type), modifier = Modifier.fillMaxWidth(),
            decorationBox = { inner -> if (value.isEmpty()) Text(hint, style = Typo.body, color = Ember.ink3); inner() })
    }
}
