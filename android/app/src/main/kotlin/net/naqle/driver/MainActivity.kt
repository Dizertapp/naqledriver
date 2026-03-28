package net.naqle.driver

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import com.paymob.paymob_sdk.PaymobSdk
import com.paymob.paymob_sdk.ui.PaymobSdkListener
import java.util.HashMap
import android.graphics.Color

class MainActivity: FlutterActivity(), PaymobSdkListener {
    private val CHANNEL = "paymob_sdk_flutter"
    private var resultCallback: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            if (call.method == "payWithPaymob") {
                this.resultCallback = result
                
                val pk = call.argument<String>("publicKey") ?: ""
                val cs = call.argument<String>("clientSecret") ?: ""
                val app = call.argument<String>("appName") ?: "Naqle Driver"

                try {
                    val sdk = PaymobSdk.Builder(this, cs, pk, this)
                        .setButtonBackgroundColor(Color.BLACK)
                        .setButtonTextColor(Color.WHITE)
                        .setAppName(app)
                        .build()
                    sdk.start()
                } catch (e: Exception) {
                    result.error("SDK_ERR", e.message, null)
                }
            } else {
                result.notImplemented()
            }
        }
    }

    override fun onSuccess(payResponse: HashMap<String, String?>) {
        resultCallback?.success("Successful")
    }

    override fun onFailure(msg: String?) {
        resultCallback?.success("Rejected")
    }

    override fun onPending() {
        resultCallback?.success("Pending")
    }
}
