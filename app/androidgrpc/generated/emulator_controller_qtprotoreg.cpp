
#include "emulator_controller.qpb.h"

#include <QtProtobuf/qprotobufregistration.h>

namespace android::emulation::control {
static QtProtobuf::ProtoTypeRegistrar ProtoTypeRegistrarEmpty(qRegisterProtobufType<Empty>);
static QtProtobuf::ProtoTypeRegistrar ProtoTypeRegistrarVmRunState(qRegisterProtobufType<VmRunState>);
static QtProtobuf::ProtoTypeRegistrar ProtoTypeRegistrarVmConfiguration(qRegisterProtobufType<VmConfiguration>);
static QtProtobuf::ProtoTypeRegistrar ProtoTypeRegistrarTouch(qRegisterProtobufType<Touch>);
static QtProtobuf::ProtoTypeRegistrar ProtoTypeRegistrarTouchEvent(qRegisterProtobufType<TouchEvent>);
static QtProtobuf::ProtoTypeRegistrar ProtoTypeRegistrarKeyboardEvent(qRegisterProtobufType<KeyboardEvent>);
static QtProtobuf::ProtoTypeRegistrar ProtoTypeRegistrarImageTransport(qRegisterProtobufType<ImageTransport>);
static QtProtobuf::ProtoTypeRegistrar ProtoTypeRegistrarFoldedDisplay(qRegisterProtobufType<FoldedDisplay>);
static QtProtobuf::ProtoTypeRegistrar ProtoTypeRegistrarImageFormat(qRegisterProtobufType<ImageFormat>);
static QtProtobuf::ProtoTypeRegistrar ProtoTypeRegistrarImage(qRegisterProtobufType<Image>);
static QtProtobuf::ProtoTypeRegistrar ProtoTypeRegistrarRotation(qRegisterProtobufType<Rotation>);
static QtProtobuf::ProtoTypeRegistrar ProtoTypeRegistrarEntry(qRegisterProtobufType<Entry>);
static QtProtobuf::ProtoTypeRegistrar ProtoTypeRegistrarEntryList(qRegisterProtobufType<EntryList>);
static QtProtobuf::ProtoTypeRegistrar ProtoTypeRegistrarEmulatorStatus(qRegisterProtobufType<EmulatorStatus>);
static QtProtobuf::ProtoTypeRegistrar ProtoTypeRegistrarParameterValue(qRegisterProtobufType<ParameterValue>);
static QtProtobuf::ProtoTypeRegistrar ProtoTypeRegistrarPhysicalModelValue(qRegisterProtobufType<PhysicalModelValue>);
static bool RegisterEmulator_controllerProtobufTypes = [](){ qRegisterProtobufTypes(); return true; }();
} // namespace android::emulation::control

