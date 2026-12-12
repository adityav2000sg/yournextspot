package com.adityavaidya.chili.ui

import android.app.Activity
import android.content.Intent
import android.net.Uri
import androidx.compose.animation.AnimatedContent
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Mail
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.credentials.CredentialManager
import androidx.credentials.CustomCredential
import androidx.credentials.GetCredentialRequest
import androidx.credentials.exceptions.GetCredentialCancellationException
import com.adityavaidya.chili.BuildConfig
import com.adityavaidya.chili.ChiliApp
import com.adityavaidya.chili.R
import com.adityavaidya.chili.data.ApiException
import com.google.android.libraries.identity.googleid.GetSignInWithGoogleOption
import com.google.android.libraries.identity.googleid.GoogleIdTokenCredential
import kotlinx.coroutines.launch

private enum class Step { Start, Email, Code }

/** The first screen: dark in both modes, pure Chili. Google or an emailed code. */
@Composable
fun SignInScreen(invite: String?) {
    CompositionLocalProvider(LocalEmber provides Ember.Night) {
        val store = ChiliApp.store
        val context = LocalContext.current
        val scope = rememberCoroutineScope()
        var step by remember { mutableStateOf(Step.Start) }
        var email by remember { mutableStateOf("") }
        var code by remember { mutableStateOf("") }
        var busy by remember { mutableStateOf(false) }
        var error by remember { mutableStateOf<String?>(null) }

        fun run(block: suspend () -> Unit) {
            busy = true; error = null
            scope.launch {
                try { block() } catch (e: ApiException) { error = e.message } catch (e: GetCredentialCancellationException) {
                } catch (e: Exception) { error = "That didn't work. Try again." }
                busy = false
            }
        }

        Box(
            Modifier.fillMaxSize().background(Ember.Night.char)
                .background(Brush.radialGradient(listOf(Ember.ember.copy(alpha = 0.38f), Ember.wine.copy(alpha = 0.18f), Color.Transparent), center = androidx.compose.ui.geometry.Offset(900f, 300f), radius = 1300f))
        ) {
            Column(Modifier.fillMaxSize().statusBarsPadding().navigationBarsPadding().imePadding().padding(horizontal = 24.dp)) {
                Row(Modifier.padding(top = 18.dp), verticalAlignment = Alignment.CenterVertically) {
                    Image(painterResource(R.drawable.chili_logo), null, Modifier.size(34.dp).clip(RoundedCornerShape(9.dp)))
                    Spacer(Modifier.size(10.dp))
                    Text("Chili", fontFamily = Bricolage, fontSize = 22.sp, color = E.ink)
                }
                Spacer(Modifier.weight(1f))
                if (invite != null) {
                    Kicker("A friend saved you a seat")
                    Spacer(Modifier.height(8.dp))
                }
                Text("Never forget", style = MaterialTheme.typography.displayLarge.copy(fontSize = 52.sp, lineHeight = 54.sp), color = E.ink)
                HotNumber("a good spot.", size = 52, night = true)
                Spacer(Modifier.height(14.dp))
                Text("The restaurants, cafés and bars you loved, ranked by you, in every city you've been.", style = MaterialTheme.typography.bodyLarge, color = E.ink2)
                Spacer(Modifier.height(34.dp))

                AnimatedContent(step, label = "step") { s ->
                    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                        when (s) {
                            Step.Start -> {
                                if (BuildConfig.GOOGLE_WEB_CLIENT_ID.isNotEmpty()) {
                                    EmberButton("Continue with Google", Modifier.fillMaxWidth(), busy = busy) {
                                        run {
                                            val option = GetSignInWithGoogleOption.Builder(BuildConfig.GOOGLE_WEB_CLIENT_ID).build()
                                            val req = GetCredentialRequest.Builder().addCredentialOption(option).build()
                                            val result = CredentialManager.create(context).getCredential(context as Activity, req)
                                            val cred = result.credential
                                            if (cred is CustomCredential && cred.type == GoogleIdTokenCredential.TYPE_GOOGLE_ID_TOKEN_CREDENTIAL) {
                                                store.signInWithGoogle(GoogleIdTokenCredential.createFrom(cred.data).idToken)
                                            } else throw ApiException("Google didn't send a sign-in back. Try email instead.")
                                        }
                                    }
                                    GlassButton("Continue with email", Modifier.fillMaxWidth(), icon = Icons.Filled.Mail) { step = Step.Email }
                                } else {
                                    EmberButton("Continue with email", Modifier.fillMaxWidth(), icon = Icons.Filled.Mail) { step = Step.Email }
                                }
                            }
                            Step.Email -> {
                                Field(email, { email = it.trim() }, "Your email", KeyboardType.Email)
                                EmberButton("Send me a code", Modifier.fillMaxWidth(), enabled = email.contains("@") && email.contains("."), busy = busy) {
                                    run { store.startEmail(email); step = Step.Code }
                                }
                                Text("Back", color = E.ink2, modifier = Modifier.align(Alignment.CenterHorizontally).padding(8.dp).press({ step = Step.Start }))
                            }
                            Step.Code -> {
                                Text("We sent a 6-digit code to $email. It lasts 10 minutes.", color = E.ink2, style = MaterialTheme.typography.bodyMedium)
                                Field(code, { code = it.filter(Char::isDigit).take(6) }, "6-digit code", KeyboardType.NumberPassword)
                                EmberButton("Sign in", Modifier.fillMaxWidth(), enabled = code.length == 6, busy = busy) {
                                    run { store.verifyEmail(email, code) }
                                }
                                Text("Use a different email", color = E.ink2, modifier = Modifier.align(Alignment.CenterHorizontally).padding(8.dp).press({ code = ""; step = Step.Email }))
                            }
                        }
                    }
                }
                if (error != null) Text(error!!, color = Ember.emberHi, style = MaterialTheme.typography.bodyMedium, modifier = Modifier.padding(top = 12.dp))
                Spacer(Modifier.height(22.dp))
                Text(
                    "By continuing you agree to Chili's privacy policy.",
                    color = E.ink3, style = MaterialTheme.typography.labelSmall,
                    modifier = Modifier.align(Alignment.CenterHorizontally).padding(bottom = 14.dp).press({
                        context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(BuildConfig.API_BASE + "/privacy")))
                    }),
                )
            }
        }
    }
}

@Composable
fun Field(value: String, onChange: (String) -> Unit, label: String, type: KeyboardType = KeyboardType.Text, modifier: Modifier = Modifier.fillMaxWidth(), singleLine: Boolean = true, minLines: Int = 1) {
    OutlinedTextField(
        value = value, onValueChange = onChange, modifier = modifier,
        placeholder = { Text(label, color = E.ink3) },
        singleLine = singleLine, minLines = minLines,
        keyboardOptions = KeyboardOptions(keyboardType = type),
        shape = RoundedCornerShape(18.dp),
        colors = OutlinedTextFieldDefaults.colors(
            focusedBorderColor = Ember.ember, unfocusedBorderColor = E.line,
            focusedContainerColor = E.wash, unfocusedContainerColor = E.wash,
            focusedTextColor = E.ink, unfocusedTextColor = E.ink, cursorColor = Ember.ember,
        ),
    )
}
