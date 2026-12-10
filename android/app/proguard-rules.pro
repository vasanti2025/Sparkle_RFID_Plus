# tflite_flutter references the optional GPU delegate. The class is not packaged,
# and R8 treats that missing reference as a release error.
-dontwarn org.tensorflow.lite.gpu.GpuDelegateFactory$Options
-dontwarn org.tensorflow.lite.gpu.**
