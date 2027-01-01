plugins { id("com.android.asset-pack") }
assetPack {
    packName.set("grapsee_art_03")
    dynamicDelivery { deliveryType.set("install-time") }
}
